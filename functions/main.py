"""The only code of Linemark that runs in the cloud: it asks OpenAI or OpenRouter for the app, so the keys never leave
Firebase.

POST /ask    {model: paid (OpenAI) | online (free, OpenRouter), question, fullQuestion, history, sources} -> a stream of token, citations, done or error
POST /small  {task: title | condense, question, history} -> {text}, always from OpenAI
POST /status {} -> {online: {ok, text}, paid: {ok, text}}
POST /delete {} -> {}, and the account with all of its data is gone
"""

import json
import logging
import os
import time

from firebase_admin import auth, firestore, initialize_app
from firebase_functions import https_fn, options
from flask import Request, Response
from werkzeug.exceptions import RequestEntityTooLarge

import answers
import money
from problem import Problem

initialize_app()

AT_ONCE = 32  # requests on one server. An answer mostly waits for the AI
os.environ["THREADS"] = str(AT_ONCE)  # or the server works on four, and lets the others wait
MOST_BYTES = 300_000
CHECK_AGAIN = 600  # seconds after which OpenAI is tested again
_worked_at = float("-inf")


def _uid(req: Request, verified: bool = True) -> str:
    try:
        user = auth.verify_id_token(req.headers.get("Authorization", "").removeprefix("Bearer "))
    except auth.CertificateFetchError as e:
        raise Problem(503, "server_error", "The server had a problem. Try again.") from e
    except (ValueError, auth.InvalidIdTokenError, auth.UserDisabledError) as e:
        raise Problem(401, "invalid_token", "Your sign-in has expired. Sign in again.") from e
    if verified and not user.get("email_verified"):
        raise Problem(403, "email_not_verified", "Verify your email address first.")
    return user["uid"]


def _is(ok: bool) -> None:
    if not ok:
        raise Problem(400, "bad_request", "The app sent something wrong. Update the app and try again.")


def _text(value, most: int, empty: bool = False) -> str:
    _is(isinstance(value, str) and len(value) <= most and (empty or bool(value.strip())))
    return value


def _list(value, most: int) -> list:
    _is(isinstance(value, list) and len(value) <= most)
    return value


def _history(value) -> list[dict]:
    out = []
    for m in _list(value, 6):
        _is(isinstance(m, dict) and isinstance(m.get("mine"), bool))
        out.append({"mine": m["mine"], "text": _text(m.get("text"), 10_000)})
    return out


def _source(s) -> dict:
    _is(isinstance(s, dict))
    sentences = [_text(x, 2000) for x in _list(s.get("sentences"), 300)]
    pages = [p if isinstance(p, int) else None for p in _list(s.get("pages"), 300)]
    _is(len(pages) == len(sentences) and sum(map(len, sentences)) <= 10_000)
    heading = s.get("heading")
    return {"id": _text(s.get("id"), 100), "documentId": _text(s.get("documentId"), 100),
            "documentName": _text(s.get("documentName"), 200), "sentences": sentences, "pages": pages,
            "heading": None if heading is None else _text(heading, 2000, empty=True)}


def _event(name: str, data: dict) -> str:
    return f"event: {name}\ndata: {json.dumps(data)}\n\n"


def _error(e: Exception) -> Problem:
    global _worked_at
    if isinstance(e, Problem):
        if e.code.startswith("ai_"):
            _worked_at = float("-inf")  # so the list of models does not say "Working" after a problem
        return e
    # Only the kind of the error: its text could contain the question.
    logging.error("unexpected error: %s", type(e).__name__)
    return Problem(500, "server_error", "The server had a problem. Try again.")


def _ask(uid: str, body: dict) -> Response:
    question = _text(body.get("question"), 2000)
    _is(body.get("model") in ("paid", "online"))
    kind = answers.FreeAnswer if body["model"] == "online" else answers.Answer
    answer = kind(question, _text(body.get("fullQuestion"), 3000), _history(body.get("history")),
                  [_source(s) for s in _list(body.get("sources"), 6)])
    reserved = answer.most_usd
    money.reserve(uid, reserved, question=True)

    def events():
        settled = False
        try:
            yield ": ok\n\n"  # the app sees at once that the function works, also during a slow search
            wrote = False
            for part in answer.text():
                wrote = True
                yield _event("token", {"text": part})
            if not wrote:
                raise Problem(502, "empty_answer", "The AI gave no answer. Try again.")
            money.settle(uid, reserved, answer.usd)
            settled = True  # before "done", because the app then asks for a title at once
            yield _event("citations", {"items": answer.citations})
            yield _event("done", {"status": "complete"})
        except Exception as e:
            problem = _error(e)
            yield _event("error", {"code": problem.code, "message": problem.message})
        finally:  # also when the user stops the answer: the app closes the connection
            if not settled:
                money.settle(uid, reserved, answer.usd)

    return Response(events(), mimetype="text/event-stream", headers={"Cache-Control": "no-store"})


def _small(uid: str, body: dict) -> Response:
    _is(body.get("task") in ("title", "condense"))
    small = answers.Small(body["task"], _text(body.get("question"), 2000), _history(body.get("history")))
    reserved = small.most_usd
    money.reserve(uid, reserved)
    try:
        return Response(json.dumps({"text": small.text()}), mimetype="application/json")
    finally:
        money.settle(uid, reserved, small.usd)


def _paid_status(uid: str) -> tuple[bool, str]:
    """OpenAI does not tell how much credit is left. So the sum is our own count, and a tiny real request, which costs
    less than a hundredth of a cent, shows if OpenAI still answers."""
    global _worked_at
    left, today = money.left(uid)
    least = answers.Answer("Hi", "Hi", [], []).most_usd  # with less, no question is accepted
    if left < least:
        return False, "Recharge needed: no credit left"
    if today < least:
        return False, "Limit reached for today"
    if time.monotonic() - _worked_at > CHECK_AGAIN:
        try:
            _small(uid, {"task": "title", "question": "Hi", "history": []})
        except Problem as e:
            return False, {"ai_no_credit": "Recharge needed: no credit left",
                           "ai_not_configured": "Not set up yet"}.get(e.code, "Not reachable right now")
        _worked_at = time.monotonic()
    return True, f"Working: about ${left:.2f} left"


def _status(uid: str, _: dict) -> Response:
    found = {"online": answers.free_status(), "paid": _paid_status(uid)}
    return Response(json.dumps({name: {"ok": ok, "text": text} for name, (ok, text) in found.items()}),
                    mimetype="application/json")


def _delete(uid: str, _: dict) -> Response:
    """The account goes last, so after a problem in the middle the user can still try again."""
    db = firestore.client()
    db.recursive_delete(db.collection("users").document(uid))
    money.forget(uid)
    try:
        auth.delete_user(uid)
    except auth.UserNotFoundError:
        pass  # the second try, after an answer that got lost
    return Response("{}", mimetype="application/json")


@https_fn.on_request(
    region="europe-west1", secrets=["OPENAI_API_KEY", "OPENROUTER_API_KEY"], invoker="public", timeout_sec=180,
    memory=options.MemoryOption.MB_512, max_instances=3,
    concurrency=AT_ONCE,
)
def ai(req: https_fn.Request) -> https_fn.Response:
    try:
        work = {"/ask": _ask, "/small": _small, "/status": _status, "/delete": _delete}.get(req.path.rstrip("/"))
        if not work or req.method != "POST":
            raise Problem(404, "not_found", "Not found.")
        uid = _uid(req, verified=work is not _delete)
        money.count(uid)
        req.max_content_length = MOST_BYTES  # also for a request that does not say how long it is
        try:
            body = req.get_json(silent=True)
        except RequestEntityTooLarge:
            body = None
        _is(isinstance(body, dict))
        return work(uid, body)
    except Exception as e:
        problem = _error(e)
        return Response(json.dumps({"error": {"code": problem.code, "message": problem.message}}),
                        status=problem.status, mimetype="application/json")
