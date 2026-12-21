import asyncio
import os
import re
from datetime import UTC, datetime
from uuid import uuid4

import firebase_admin
from firebase_admin import auth, exceptions

from app.runtime import IdentityUnavailable, VerifiedIdentity
from app.settings import Settings


def validate_identity_settings(settings: Settings) -> None:
    # The SDK changes token verification when this variable is present.
    if "FIREBASE_AUTH_EMULATOR_HOST" in os.environ:
        raise RuntimeError("Remove FIREBASE_AUTH_EMULATOR_HOST to start AI Tutor.")
    if settings.identity_mode == "disabled":
        return
    if settings.identity_mode != "firebase" or len(settings.identity_key.encode()) < 32:
        raise RuntimeError("Firebase identity requires a server identity key of at least 32 bytes.")


class FirebaseIdentity:
    def __init__(self, settings: Settings):
        validate_identity_settings(settings)
        credentials = firebase_admin.credentials.ApplicationDefault()
        credentials.get_credential()
        project = credentials.project_id or ""
        if project.startswith("demo-") or not re.fullmatch(
            r"[a-z][a-z0-9-]{4,28}[a-z0-9]", project
        ):
            raise RuntimeError("Firebase Admin credentials must identify a real project.")
        self._app = firebase_admin.initialize_app(
            credential=credentials,
            options={"projectId": project, "httpTimeout": 4},
            name=f"ai-tutor-identity-{uuid4()}",
        )

    def close(self) -> None:
        firebase_admin.delete_app(self._app)

    async def parent_uid(self, email: str | None, uid: str | None) -> str:
        try:
            if email:
                account = await asyncio.to_thread(auth.get_user_by_email, email, app=self._app)
            else:
                account = await asyncio.to_thread(auth.get_user, uid, app=self._app)
        except auth.UserNotFoundError:
            raise ValueError(
                "Sign in to Firebase or create and verify the parent account first."
            ) from None
        except exceptions.FirebaseError:
            raise IdentityUnavailable from None
        if (
            account.disabled
            or not account.email_verified
            or not account.email
            or account.uid.startswith("device-")
        ):
            raise ValueError("Use an enabled parent account with a verified email address.")
        return account.uid

    async def resolve(self, bearer_token: str) -> VerifiedIdentity | None:
        return await asyncio.to_thread(self._verify, bearer_token)

    async def verified_emails(self, uids: list[str]) -> dict[str, str]:
        try:
            result = await asyncio.to_thread(
                auth.get_users, [auth.UidIdentifier(uid) for uid in uids], app=self._app
            )
        except exceptions.FirebaseError:
            raise IdentityUnavailable from None
        return {
            user.uid: user.email.lower()
            for user in result.users
            if not user.disabled
            and user.email_verified
            and user.email
            and not user.uid.startswith("device-")
        }

    def _verify(self, token: str) -> VerifiedIdentity | None:
        try:
            claims = auth.verify_id_token(token, app=self._app, check_revoked=True)
            issued, signed_in, expires = (claims[key] for key in ("iat", "auth_time", "exp"))
            if any(type(value) is not int for value in (issued, signed_in, expires)):
                return None
            now = datetime.now(UTC).timestamp()
            if not 0 < signed_in <= issued <= now < expires:
                return None
            email = claims.get("email")
            if not isinstance(email, str):
                email = None
            verified = claims.get("email_verified") is True
            return VerifiedIdentity(
                claims["uid"],
                datetime.fromtimestamp(signed_in, UTC),
                datetime.fromtimestamp(expires, UTC),
                email if verified else None,
                None if verified else email,
            )
        except (auth.InvalidIdTokenError, auth.UserDisabledError, auth.UserNotFoundError):
            return None
        except (KeyError, TypeError, ValueError, OverflowError, OSError):
            return None
        except exceptions.FirebaseError:
            raise IdentityUnavailable from None

    async def mint_device_token(self, uid: str) -> str:
        try:
            token = await asyncio.to_thread(auth.create_custom_token, uid, app=self._app)
            return token.decode("ascii")
        except exceptions.FirebaseError:
            raise IdentityUnavailable from None
