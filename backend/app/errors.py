"""One error format for the whole API: {"error": {"code": ..., "message": ...}}."""

import logging

import asyncpg
from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from google.api_core.exceptions import GoogleAPICallError, RetryError
from starlette.exceptions import HTTPException

log = logging.getLogger("aia")


class AppError(Exception):
    def __init__(self, status: int, code: str, message: str):
        super().__init__(code)
        self.status, self.code, self.message = status, code, message


def _json(status: int, code: str, message: str) -> JSONResponse:
    return JSONResponse({"error": {"code": code, "message": message}}, status_code=status)


def install(app: FastAPI) -> None:
    @app.exception_handler(AppError)
    async def _app_error(_: Request, e: AppError):
        return _json(e.status, e.code, e.message)

    @app.exception_handler(RequestValidationError)
    async def _invalid(_: Request, e: RequestValidationError):
        fields = ", ".join(str(err["loc"][-1]) for err in e.errors())
        return _json(400, "invalid_request", f"Check these fields: {fields}")

    @app.exception_handler(HTTPException)
    async def _http(_: Request, e: HTTPException):
        return _json(e.status_code, "http_error", str(e.detail))

    async def _database_down(_: Request, e: Exception):
        log.error("database unavailable: %s", type(e).__name__)
        return _json(503, "database_unavailable", "The server cannot reach its database. Try again soon.")

    for kind in (asyncpg.PostgresConnectionError, asyncpg.CannotConnectNowError, asyncpg.InterfaceError, OSError):
        app.add_exception_handler(kind, _database_down)

    async def _chats_down(_: Request, e: Exception):
        log.error("chat storage unavailable: %s", type(e).__name__)
        return _json(503, "chats_unavailable", "The server cannot reach the chat storage. Try again soon.")

    for kind in (GoogleAPICallError, RetryError):
        app.add_exception_handler(kind, _chats_down)

    @app.exception_handler(Exception)
    async def _unexpected(_: Request, e: Exception):
        log.error("unexpected error", exc_info=e)
        return _json(500, "internal_error", "Something went wrong. Try again.")
