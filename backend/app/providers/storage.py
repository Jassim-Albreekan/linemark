"""Uploaded files. A local folder now; for S3, write the same three functions with boto3."""

import re
from pathlib import Path

from ..config import settings


def _path(key: str) -> Path:
    # The key is always an ID that the server made, never a file name from the user.
    if not re.fullmatch(r"[0-9a-f-]{36}", key):
        raise ValueError("bad storage key")
    return settings.upload_dir / key


def put(key: str, data: bytes) -> None:
    settings.upload_dir.mkdir(parents=True, exist_ok=True)
    _path(key).write_bytes(data)


def get(key: str) -> bytes:
    return _path(key).read_bytes()


def delete(key: str) -> None:
    _path(key).unlink(missing_ok=True)
