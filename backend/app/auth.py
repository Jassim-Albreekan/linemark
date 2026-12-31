"""Who is calling? The user ID always comes from the verified Firebase token."""

from typing import Annotated

import firebase_admin
from fastapi import Depends, Header
from firebase_admin import auth

from .config import settings
from .errors import AppError

_app = firebase_admin.initialize_app(options={"projectId": settings.firebase_project})


# A plain "def": FastAPI runs it in a thread, because the check can download Google's public keys.
def current_user(authorization: Annotated[str | None, Header()] = None) -> str:
    scheme, _, token = (authorization or "").partition(" ")
    if scheme.lower() != "bearer" or not token:
        raise AppError(401, "missing_token", "Sign in first.")
    try:
        claims = auth.verify_id_token(token, app=_app)
    except auth.CertificateFetchError:
        raise AppError(503, "auth_unavailable", "The sign-in service cannot be reached. Try again soon.") from None
    except (auth.InvalidIdTokenError, auth.UserDisabledError, ValueError):
        raise AppError(401, "invalid_token", "Your sign-in is not valid any more. Sign in again.") from None
    if not claims.get("email_verified"):
        raise AppError(403, "email_not_verified", "Verify your email address first.")
    return claims["uid"]


User = Annotated[str, Depends(current_user)]
