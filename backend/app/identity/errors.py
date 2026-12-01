from __future__ import annotations

from enum import Enum


class IdentityError(Exception):
    def __init__(self, failure: Failure) -> None:
        self.failure = failure


class Failure(Enum):
    AUTH_REQUIRED = (401, "Sign in to continue.")
    PARENT_REQUIRED = (403, "This action requires parent access.")
    ADMIN_REQUIRED = (403, "This action requires the installation administrator.")
    FAMILY_OWNER_REQUIRED = (403, "This action requires the family owner.")
    INVITATION_UNAVAILABLE = (404, "This invitation has expired or is unavailable.")
    INVITATION_EMAIL_MISMATCH = (403, "Sign in with the verified email that was invited.")
    PARENT_ALREADY_MEMBER = (409, "This account already belongs to a family.")
    REAUTH_REQUIRED = (403, "Sign in again as a parent to continue.")
    EMAIL_VERIFICATION_REQUIRED = (403, "Verify your email and sign in again.")
    PARENT_APPROVAL_REQUIRED = (403, "Your request is waiting for administrator approval.")
    WORKSPACE_LOCKED = (403, "Unlock the parent workspace again.")
    WORKSPACE_DEVICE_REVOKED = (403, "The shared device was removed. Try switching again.")
    INCORRECT_PIN = (403, "Check the parent PIN and try again.")
    PIN_RATE_LIMIT = (429, "Too many PIN attempts. Wait or sign in as a parent.")
    CHILD_DISABLED = (403, "This child is disabled.")
    NOT_FOUND = (404, "This record is unavailable.")
    PAIRING_UNAVAILABLE = (404, "This pairing code is unavailable.")
    VERSION_CONFLICT = (409, "The record changed. Refresh and try again.")
    REQUEST_CONFLICT = (409, "This request key was already used.")
    ATTEMPT_CLOSED = (409, "An answer has already been recorded for this exercise.")
    EXAM_TIME_ENDED = (409, "Time for this paper has ended.")
    EXAM_IN_PROGRESS = (409, "Finish the active paper before opening another lesson.")
    EXAM_TUTOR_UNAVAILABLE = (
        409,
        "Tutor is available after you submit the timed paper or time runs out.",
    )
    DICTATION_AUDIO_REQUIRED = (
        409,
        "Prepare pronunciation for every word before assigning this list.",
    )
    DICTATION_EXAM_WAIT = (409, "This word's time is still running.")
    SPEECH_UNAVAILABLE = (503, "Voice is unavailable. You can continue with text.")
    VOICE_LIMIT = (429, "The voice time for this child has been used.")
    PRACTICE_AI_UNAVAILABLE = (503, "Set the LiteLLM URL, model and key in backend/.env.")
    EXERCISE_ATTACHMENT_LIMIT = (
        413,
        "Attach up to six files, up to 8 MiB in total and 64 KiB per text file.",
    )
    EXERCISE_ATTACHMENT_INVALID = (422, "Choose a readable PDF, PNG, JPEG or UTF-8 text file.")
    DICTATION_REFERENCE_EMPTY = (422, "Use a readable word list with one entry per line.")
    DICTATION_MIXED_LANGUAGE = (
        422,
        "Use either Chinese or English in each dictation. Split mixed entries into separate dictations.",
    )
    DICTATION_REFERENCE_LANGUAGE_MISMATCH = (
        422,
        "The text is in a different language. Select the matching dictation language and scan again.",
    )
    DICTATION_WORD_LIMIT = (422, "Keep the combined word list to 50 entries or fewer.")
    DICTATION_WORD_INVALID = (
        422,
        "Enter distinct words, phrases or sentences in the selected language (English: 160 characters, Chinese: 48).",
    )
    DICTATION_READ_FAILED = (
        503,
        "AI could not read the word list from these attachments. Try again.",
    )
    PRACTICE_BRIEF_PRIVATE = (
        422,
        "Use a generic practice brief and remove names or personal details.",
    )
    PRACTICE_ANSWER_REVEALED = (
        422,
        "A question gives away its answer. Revise the question or draft again.",
    )
    DRAFT_RETRY_CLOSED = (409, "This draft was already saved or removed.")
    PRACTICE_DRAFT_BUSY = (409, "A practice draft is still being generated. Try again shortly.")
    PRACTICE_DRAFT_FAILED = (503, "AI could not create a usable practice draft. Try again.")
    PRACTICE_INVALID_QUESTIONS = (422, "Check the questions, answers and source quotes.")
    PRACTICE_SKILL_PRIVATE = (422, "Use skill labels without names, contact details or links.")
    CHILD_REQUIRED = (403, "This action requires child access.")
    INVALID_REQUEST = (422, "Check the request and try again.")
    UNSUPPORTED_FILE = (422, "Choose a supported PDF, PNG or JPEG file.")
    FILE_TOO_LARGE = (413, "Choose a file of 25 MiB or smaller.")
    HOMEWORK_SESSION_REQUIRED = (403, "An active homework session is required.")
    UPLOAD_LIMIT = (429, "The material upload limit has been reached.")
    RATE_LIMIT = (429, "Wait before trying another pairing code.")
    IDENTITY_UNAVAILABLE = (503, "Sign-in service is temporarily unavailable.")

    def error(self) -> IdentityError:
        return IdentityError(self)
