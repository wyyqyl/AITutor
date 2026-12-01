import asyncio
import logging
import signal
import sys

from sqlalchemy.exc import SQLAlchemyError

from app.database import migration_head, open_engine, schema_ready
from app.materials.jobs import run_one
from app.practice_sets.provider import LiteLLMDraftProvider, configured_route
from app.privacy.removal import cleanup_next
from app.privacy.retention import expire_next, unlink_expired
from app.runtime import UtcClock
from app.settings import Settings
from app.speech import AzureSpeech
from app.tasks.audio import run_one as prepare_audio
from app.tasks.draft_jobs import serve as run_exercise_queue
from app.tasks.draft_notifications import FirebaseDraftNotifications

logger = logging.getLogger(__name__)


async def serve() -> None:
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    if sys.platform != "win32":
        loop.add_signal_handler(signal.SIGTERM, stop.set)
    settings = Settings.from_environment()
    engine = open_engine(settings)
    queue = notifier = None
    try:
        if not await schema_ready(engine, migration_head()):
            raise SystemExit("Worker unavailable: database schema is not ready.")
        logger.info("Worker ready")
        clock = UtcClock()
        speech = AzureSpeech.configured()
        route = configured_route()
        drafts = LiteLLMDraftProvider(route) if route else None
        notifier = FirebaseDraftNotifications() if settings.exercise_push else None
        queue = asyncio.create_task(run_exercise_queue(engine, clock, stop, drafts, notifier))
        next_privacy_check = 0.0
        while not stop.is_set():
            if loop.time() >= next_privacy_check and not stop.is_set():
                next_privacy_check = loop.time() + 30
                try:
                    for _ in range(8):
                        if stop.is_set() or not await cleanup_next(
                            engine, settings.material_root, clock
                        ):
                            break
                    if settings.privacy_maintenance and not stop.is_set():
                        await expire_next(engine, clock)
                        for _ in range(16):
                            if stop.is_set() or not await unlink_expired(
                                engine, settings.material_root
                            ):
                                break
                except (OSError, SQLAlchemyError):
                    logger.warning("Privacy cleanup will retry")
            handled = await run_one(engine, settings.material_root, clock)
            if speech is not None and not stop.is_set():
                try:
                    handled = await prepare_audio(engine, speech, clock) or handled
                except SQLAlchemyError:
                    logger.warning("Exercise audio preparation will retry")
            if not handled:
                try:
                    await asyncio.wait_for(stop.wait(), timeout=2)
                except TimeoutError:
                    pass
    finally:
        if queue is not None:
            queue.cancel()
            await asyncio.gather(queue, return_exceptions=True)
        if notifier is not None:
            notifier.close()
        await engine.dispose()


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    asyncio.run(serve(), loop_factory=asyncio.SelectorEventLoop)
