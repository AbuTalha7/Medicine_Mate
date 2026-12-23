import json
import os
from collections.abc import Mapping
from typing import Protocol

from fastapi import HTTPException, Request, status
from firebase_admin import (
    app_check,
    auth,
    credentials,
    exceptions,
    firestore,
    get_app,
    initialize_app,
)
from google.auth.credentials import AnonymousCredentials

from .config import (
    DEVELOPMENT_CLOUD_PROJECT_ID,
    EMULATOR_RUNTIME_MODE,
    RENDER_FREE_RUNTIME_MODE,
    SUPPORTED_LOCAL_EMULATOR_PROJECT_IDS,
    Settings,
)


class TokenVerifier(Protocol):
    def verify_id_token(self, token: str) -> Mapping[str, object]: ...

    def verify_app_check_token(self, token: str) -> Mapping[str, object]: ...


def firebase_admin_app(settings: Settings):
    if settings.runtime_mode == EMULATOR_RUNTIME_MODE:
        if settings.firebase_project_id not in SUPPORTED_LOCAL_EMULATOR_PROJECT_IDS:
            raise ValueError(
                "Only the isolated local Firebase Emulator projects are allowed."
            )
        if (
            os.environ.get("FIREBASE_AUTH_EMULATOR_HOST")
            != settings.auth_emulator_host
        ):
            raise ValueError(
                "Firebase Auth Emulator configuration does not match settings."
            )
        if (
            os.environ.get("FIRESTORE_EMULATOR_HOST")
            != settings.firestore_emulator_host
        ):
            raise ValueError(
                "Firestore Emulator configuration does not match settings."
            )
        app_name = f"medicinemate-local-emulator-{settings.firebase_project_id}"
        credential = AnonymousCredentials()
        options = {"projectId": settings.firebase_project_id}
    elif settings.runtime_mode == RENDER_FREE_RUNTIME_MODE:
        if (
            os.environ.get("APP_ENV") != "development_cloud"
            or os.environ.get("FIREBASE_PROJECT_ID")
            != DEVELOPMENT_CLOUD_PROJECT_ID
            or settings.firebase_project_id != DEVELOPMENT_CLOUD_PROJECT_ID
            or any(
                os.environ.get(name)
                for name in (
                    "FIREBASE_AUTH_EMULATOR_HOST",
                    "FIRESTORE_EMULATOR_HOST",
                    "STORAGE_EMULATOR_HOST",
                    "FIREBASE_STORAGE_EMULATOR_HOST",
                )
            )
        ):
            raise ValueError(
                "Render Firebase configuration is restricted to DevelopmentCloud."
            )
        service_account = json.loads(settings.firebase_service_account_json or "")
        app_name = "medicinemate-render-development"
        credential = credentials.Certificate(service_account)
        options = {"projectId": DEVELOPMENT_CLOUD_PROJECT_ID}
        if settings.storage_bucket:
            options["storageBucket"] = settings.storage_bucket
    else:
        raise ValueError("The Firebase Admin runtime mode is not supported.")

    try:
        firebase_app = get_app(app_name)
    except ValueError:
        firebase_app = initialize_app(
            credential=credential,
            options=options,
            name=app_name,
        )
    if firebase_app.project_id != settings.firebase_project_id:
        raise ValueError("Firebase Admin SDK initialized for an unexpected project.")
    return firebase_app


class FirebaseAdminTokenVerifier:
    def __init__(self, settings: Settings):
        self._settings = settings

    def verify_id_token(self, token: str) -> Mapping[str, object]:
        decoded = auth.verify_id_token(
            token,
            app=firebase_admin_app(self._settings),
            check_revoked=True,
        )
        return decoded

    def verify_app_check_token(self, token: str) -> Mapping[str, object]:
        decoded = app_check.verify_token(
            token,
            app=firebase_admin_app(self._settings),
        )
        return decoded


def require_verified_identity(request: Request) -> str:
    authorization = request.headers.get("authorization", "")
    scheme, separator, id_token = authorization.partition(" ")
    app_check_token = request.headers.get("x-firebase-appcheck", "").strip()
    if (
        scheme.casefold() != "bearer"
        or not separator
        or not id_token.strip()
        or not app_check_token
    ):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="unauthorized",
        )

    verifier: TokenVerifier = request.app.state.token_verifier
    try:
        claims = verifier.verify_id_token(id_token.strip())
        uid = claims.get("uid")
        if not isinstance(uid, str) or not uid.strip():
            raise ValueError("Verified Firebase token has no user ID.")
    except (exceptions.FirebaseError, ValueError) as error:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="unauthorized",
        ) from error

    try:
        verifier.verify_app_check_token(app_check_token)
    except (exceptions.FirebaseError, ValueError) as error:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="unauthorized",
        ) from error
    return uid
