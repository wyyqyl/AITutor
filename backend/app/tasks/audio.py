import json
from datetime import timedelta
from io import BytesIO
from wave import Error as WaveError
from wave import open as wave_open

from sqlalchemy import text

from app.focus.ledger import execute, row
from app.identity.errors import Failure, IdentityError
from app.practice_sets.rules import brief_allowed
from app.speech import MAX_SPEECH_BYTES, MAX_SPEECH_SECONDS, PUNCTUATION, speak_punctuation
from app.tasks.contracts import DICTATION_VOICES

AUDIO_STATUS = """
    LEFT JOIN LATERAL (
        SELECT count(*) FILTER (WHERE wav IS NOT NULL) AS audio_ready,
               coalesce(jsonb_agg(jsonb_build_object('position',position,'voice',voice)
                  ORDER BY position,voice) FILTER (WHERE wav IS NOT NULL),'[]') AS audio_clips,
               coalesce(jsonb_agg(jsonb_build_object('position',position,'voice',voice)
                  ORDER BY position,voice) FILTER (WHERE failed),'[]') AS audio_issues
        FROM dictation_audio WHERE (task_id,task_version)=(t.id,t.version)
    ) a ON true
"""
STORED_AUDIO = """
    FROM practice_set_items i JOIN task_assignments a ON a.practice_id=i.set_id
    JOIN dictation_audio d ON (d.task_id,d.task_version,d.position)=(a.task_id,a.task_version,i.position-1)
    WHERE i.item_version_id=:item AND d.wav IS NOT NULL
"""
ITEM_VOICES = (
    """
    LEFT JOIN LATERAL (
        SELECT jsonb_agg(d.voice ORDER BY d.voice) AS voices
        """
    + STORED_AUDIO.replace(":item", "v.id")
    + """
    ) speech ON true
"""
)


async def allowed_words(db, household, words):
    names = await db.scalars(
        text("SELECT alias FROM children WHERE household_id=:household"),
        {"household": household},
    )
    aliases = list(names)
    return all(brief_allowed(word, aliases) for word in words)


async def needs_punctuation_audio(db, task_id, task):
    if task.kind != "dictation":
        return False
    positions = [index for index, word in enumerate(task.words) if PUNCTUATION.search(word)]
    if not positions:
        return False
    return await db.scalar(
        text("""
            SELECT EXISTS (
                SELECT 1 FROM dictation_audio WHERE (task_id,task_version)=(:task,:version)
                  AND position=ANY(CAST(:positions AS integer[])) AND NOT punctuation_names
            )
        """),
        {"task": task_id, "version": task.version, "positions": positions},
    )


async def enqueue(db, household, task):
    words = task.spoken_words()
    if not words or not task.enabled:
        return
    if not await allowed_words(db, household, words.values()):
        raise Failure.PRACTICE_BRIEF_PRIVATE.error()
    clips = [
        dict(
            position=position,
            word=word,
            voice=voice,
            punctuation_names=task.kind == "dictation" and bool(PUNCTUATION.search(word)),
        )
        for position, word in words.items()
        for voice in DICTATION_VOICES[task.audio_subject(position)]
    ]
    await execute(
        db,
        """
        INSERT INTO dictation_audio(task_id,task_version,position,voice,word,punctuation_names,wav,seconds)
        SELECT :task,:version,c.position,c.voice,c.word,c.punctuation_names,cached.wav,cached.seconds
        FROM jsonb_to_recordset(CAST(:clips AS jsonb))
          c(position integer, word text, voice text, punctuation_names boolean)
        LEFT JOIN LATERAL (
            SELECT wav,seconds FROM dictation_audio
            WHERE task_id=:task AND word=c.word AND voice=c.voice
              AND punctuation_names=c.punctuation_names AND wav IS NOT NULL
            ORDER BY task_version DESC LIMIT 1
        ) cached ON true
        ON CONFLICT DO NOTHING
        """,
        task=task.id,
        version=task.version,
        clips=json.dumps(clips),
    )


async def run_one(engine, speech, clock):
    now = clock.now()
    lease = now + timedelta(seconds=30)
    async with engine.begin() as db:
        job = await row(
            db,
            """
            SELECT d.task_id,d.task_version,d.position,d.voice,d.word,d.punctuation_names,t.household_id
            FROM dictation_audio d JOIN household_tasks t ON t.id=d.task_id
            WHERE d.wav IS NULL AND NOT d.failed AND d.word IS NOT NULL
              AND (d.lease_until IS NULL OR d.lease_until <= :now)
              AND t.reviewed AND t.enabled AND t.deleted_at IS NULL AND (
                t.version=d.task_version OR EXISTS (
                  SELECT 1 FROM task_assignments a WHERE (a.task_id,a.task_version)=(d.task_id,d.task_version)
                  AND a.removed_at IS NULL
                )
              )
            ORDER BY d.lease_until NULLS FIRST,t.created_at,d.position,d.voice
            LIMIT 1 FOR UPDATE OF d SKIP LOCKED
            """,
            now=now,
        )
        if job is None:
            return False
        scope = {field: job[field] for field in ("task_id", "task_version", "position", "voice")}
        permitted = await allowed_words(db, job["household_id"], [job["word"]])
        await execute(
            db,
            """
            UPDATE dictation_audio SET lease_until=:lease
            WHERE (task_id,task_version,position,voice)=(:task_id,:task_version,:position,:voice)
            """,
            **scope,
            lease=lease,
        )
    wav, seconds = None, None
    if permitted:
        try:
            voice, word = job["voice"], job["word"]
            spoken = speak_punctuation(voice, word) if job["punctuation_names"] else word
            rendered = await speech.synthesize(voice, spoken)
            with wave_open(BytesIO(rendered), "rb") as clip:
                length = clip.getnframes() / clip.getframerate()
            if 0 < length <= MAX_SPEECH_SECONDS and 44 <= len(rendered) <= MAX_SPEECH_BYTES:
                wav, seconds = rendered, length
        except (IdentityError, WaveError, EOFError, ZeroDivisionError, ValueError):
            pass
    async with engine.begin() as db:
        await execute(
            db,
            """
            UPDATE dictation_audio SET wav=:wav,seconds=:seconds,failed=:failed,lease_until=NULL
            WHERE (task_id,task_version,position,voice)=(:task_id,:task_version,:position,:voice)
              AND lease_until=:lease AND wav IS NULL
            """,
            **scope,
            wav=wav,
            seconds=seconds,
            failed=wav is None,
            lease=lease,
        )
        if wav is not None:
            await execute(
                db,
                """
                UPDATE dictation_audio SET wav=:wav,seconds=:seconds,failed=false,lease_until=NULL
                WHERE task_id=:task AND task_version=:version AND voice=:voice AND word=:word
                  AND punctuation_names=:punctuation_names AND wav IS NULL
                  AND (lease_until IS NULL OR lease_until<=:now)
            """,
                task=job["task_id"],
                version=job["task_version"],
                voice=job["voice"],
                word=job["word"],
                punctuation_names=job["punctuation_names"],
                wav=wav,
                seconds=seconds,
                now=clock.now(),
            )
    return True


async def voices_for(db, assignment):
    words = len(assignment["snapshot"].get("words", []))
    if not words:
        return []
    voices = await db.scalars(
        text("""
            SELECT voice FROM dictation_audio
            WHERE (task_id,task_version)=(:task,:version) AND wav IS NOT NULL
            GROUP BY voice HAVING count(*)=:words
        """),
        {"task": assignment["task_id"], "version": assignment["task_version"], "words": words},
    )
    preferred = assignment["snapshot"].get("voice")
    return sorted(voices, key=lambda voice: (voice != preferred, voice))


async def stored_clip(db, item, voice):
    saved = await row(
        db, "SELECT d.wav " + STORED_AUDIO + " AND d.voice=:voice", item=item, voice=voice
    )
    if saved is None:
        raise Failure.NOT_FOUND.error()
    return bytes(saved["wav"])
