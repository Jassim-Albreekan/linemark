"""Stands in for OpenAI and OpenRouter on this computer, with replies in the format of their documentation.
Costs nothing.

python tests/fake_openai.py   then the function needs OPENAI_BASE_URL and OPENROUTER_BASE_URL=http://127.0.0.1:8098/v1
"""

import json
import re
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SEARCH = {"type": "web_search_call", "id": "ws", "status": "completed", "action": {"type": "search", "queries": ["q"]}}


def web_reply(*texts, end="completed", searches=1, annotations=(), **response) -> list[dict]:
    events = [{"type": "response.output_item.added", "output_index": 0, "item": SEARCH}] * searches
    events += [{"type": "response.output_text.delta", "item_id": "m", "output_index": 1, "content_index": 0,
                "delta": t, "logprobs": []} for t in texts]
    events += [{"type": "response.output_text.annotation.added", "item_id": "m", "output_index": 1,
                "content_index": 0, "annotation_index": i,
                "annotation": {"type": "url_citation", "start_index": 0, "end_index": 1, "url": u, "title": t}}
               for i, (u, t) in enumerate(annotations)]
    if end:
        events.append({"type": f"response.{end}", "response": {
            "id": "r", "object": "response", "created_at": 1, "model": "m", "output": [], "status": end,
            "usage": {"input_tokens": 9000, "output_tokens": 50, "total_tokens": 9050}, **response}})
    return [{"sequence_number": n, **e} for n, e in enumerate(events)]


class FakeOpenAI(ThreadingHTTPServer):
    def __init__(self, port: int = 0):
        super().__init__(("127.0.0.1", port), Handler)
        self.requests: list[tuple[str, dict]] = []
        self.events: list[dict] | None = None  # the next streamed answer
        self.error: tuple[int, str | None] | None = None  # status and code
        self.free: list[list | tuple] = []  # the next replies of OpenRouter: pieces of a stream, or (status, message)
        self.free_left: int | None = 50  # what OpenRouter says about today
        self.silence = 0.0  # seconds before the reply
        self.pause = 0.0  # seconds between two pieces
        self.url = f"http://127.0.0.1:{self.server_port}/v1"

    def handle_error(self, request, client_address):
        pass  # the function closes the connection when the user stops an answer


class Handler(BaseHTTPRequestHandler):
    server: FakeOpenAI

    def log_message(self, *_):
        pass

    def _json(self, status: int, body: dict) -> None:
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        """OpenRouter's information about the key."""
        self.server.requests.append((self.path, {}))
        left = self.server.free_left
        if self.server.error:
            self._json(self.server.error[0], {"error": {"message": "secret detail", "code": self.server.error[0]}})
        else:
            self._json(200, {"data": {"label": "secret", "free_model_daily_requests": left if left is None else
                                      {"used": 50 - left, "limit": 50, "remaining": left}}})

    def do_POST(self):
        body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.requests.append((self.path, body))
        time.sleep(self.server.silence)
        if self.server.error:
            status, code = self.server.error
            self._json(status, {"error": {"message": "secret detail", "code": code, "type": "x"}})
        elif body.get("stream") and self.path.endswith("/chat/completions"):
            self._free(body)
        elif self.path.endswith("/chat/completions"):
            last = body["messages"][-1]["content"].splitlines()[-1]
            self._json(200, {"id": "c", "object": "chat.completion", "created": 1, "model": "m", "choices": [
                {"index": 0, "finish_reason": "stop", "message": {"role": "assistant", "content": last[:50]}}],
                "usage": {"prompt_tokens": 100, "completion_tokens": 10, "total_tokens": 110}})
        else:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.end_headers()
            for e in self.server.events or self._echo(body["input"][-1]["content"]):
                self.wfile.write(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n".encode())
                self.wfile.flush()
                time.sleep(self.server.pause)

    def _free(self, body: dict) -> None:
        reply = self.server.free.pop(0) if self.server.free else None
        if isinstance(reply, tuple):
            self._json(reply[0], {"error": {"message": reply[1], "code": reply[0]}})
            return
        if reply is None:
            last = body["messages"][-1]["content"]
            first = re.search(r"^\[1\] (.*)$", last, re.M)
            words = f"Fake OpenRouter says: {first[1]} [1]" if first else last.splitlines()[-1][:80]
            reply = re.findall(r"\S+\s*", words) * (30 if "long" in last.lower() else 1)
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        self.wfile.write(b": OPENROUTER PROCESSING\n\n")
        end = "stop"
        for part in [*reply, None]:
            chunk = {"id": "g", "object": "chat.completion.chunk", "created": 1, "model": "some/model:free"}
            if isinstance(part, int):  # an error in the middle
                chunk |= {"error": {"code": part, "message": "secret detail"}}
                part, end = "", "error"
            elif part and part.startswith("finish:"):
                end = part.removeprefix("finish:")
                continue
            done = part is None or end == "error"
            chunk["choices"] = [{"index": 0, "delta": {"role": "assistant", "content": part or ""},
                                 "finish_reason": end if done else None}]
            self.wfile.write(f"data: {json.dumps(chunk)}\n\n".encode())
            self.wfile.flush()
            if end == "error":
                break
            time.sleep(self.server.pause)
        self.wfile.write(b"data: [DONE]\n\n")

    def _echo(self, prompt: str) -> list[dict]:
        """Without a prepared answer: the first sentence of the documents and a web page."""
        first = re.search(r"^\[1\] (.*)$", prompt, re.M)
        words = re.findall(r"\S+\s*", f"Fake OpenAI says: {first[1] if first else 'Hello.'}")
        if "long" in prompt.lower():  # time to press Stop
            words *= 30
        return web_reply(*words, *([" [1]"] if first else []), " ([example.com](https://example.com/))")


if __name__ == "__main__":
    server = FakeOpenAI(8098)
    server.pause = 0.15
    print("fake OpenAI on", server.url, flush=True)
    server.serve_forever()
