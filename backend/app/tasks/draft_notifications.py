import asyncio
import logging
from datetime import UTC, datetime

import firebase_admin
from firebase_admin import exceptions, messaging

from app.tasks.draft_jobs import NOTICE_TTL

logger = logging.getLogger(__name__)


class FirebaseDraftNotifications:
    def __init__(self):
        self._app = firebase_admin.initialize_app(options={"httpTimeout": 5}, name="exercise-push")

    def close(self) -> None:
        firebase_admin.delete_app(self._app)

    async def send(self, notice) -> None:
        text = (
            "練習生成已結束。請到資料庫查看結果。"
            if notice.language == "zh-HK"
            else "Exercise generation finished. Open the Library to see the result."
        )
        expires = int((datetime.now(UTC) + NOTICE_TTL).timestamp())
        message = messaging.Message(
            fid=notice.installation_id,
            data={"kind": "exercise-draft"},
            notification=messaging.Notification(title="AI Tutor", body=text),
            android=messaging.AndroidConfig(ttl=NOTICE_TTL),
            webpush=messaging.WebpushConfig(headers={"TTL": str(int(NOTICE_TTL.total_seconds()))}),
            apns=messaging.APNSConfig(headers={"apns-expiration": str(expires)}),
        )
        try:
            await asyncio.to_thread(messaging.send, message, app=self._app)
        except (exceptions.FirebaseError, OSError, ValueError):
            logger.warning("Exercise completion push could not be delivered")
