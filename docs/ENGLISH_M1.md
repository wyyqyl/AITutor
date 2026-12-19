# English practice · Milestone 1

Updated locally on 21 December 2026. [Specification](AITutor_English_Learning_Spec.md) · [Project status](STATUS.md)

## Try the workflows

| Who | Where | What to try |
| --- | --- | --- |
| Parent | Library → English dictation | Create a list with “game” and “The kitten is fluffy.” Leave **Adaptive spelling practice** on, save and assign the list. While recordings are incomplete, **Read aloud myself** lets you assign a copy you can read to the child. This action disappears when all recordings are ready. |
| Child | Today → tap an English dictation → **Practice** | Turn on **Type my answers**. Choose the voice and speed in **Round settings**, adjust **Autoplay** and **Plays per word**, then tap **Start practice**. For “game”, try typing “gam”, check the missing “e” and revise your answer. History keeps the first answer. |
| Parent | Library → **Create exercises** → **Practice** → **English** → **Question types** → **Sentence practice** | Describe the skill, choose the grade, difficulty and count, then generate or import a draft. Review it, save it and assign it to a child and date. |
| Child | Today → tap a sentence assignment | Choose a form, reorder chunks or write a sentence. Before feedback, use the optional Capitals, Order, Punctuation and Spelling checklist. Pause and resume to recover the saved draft and checks. |
| Parent | Progress → **Answers** → **English history** | Choose Spelling or Sentences. Review a target over all dates, correct a result with a reason or assign another example. For paper work, enter responses in order, identify blank, unclear or unattempted items, record help, preview and confirm. |

## Adaptive spelling practice

New English dictations have this switch on by default. To use it with an older list, open the list in Library, turn it on, save and assign the saved version. Existing assignments keep their settings.

In **Practice** with **Type my answers** on, try “The kiten is fluffy.” The app highlights the missing letter. When several words are wrong, it gives priority to a word the child has missed before. The child can get one follow-up per missed or unknown entry. Correct answers and skipped entries move on without an extra question.

With a matching example ready, the child might see `I posted a ___ to my friend.` to practise the double **t** in “letter”. Without one, the child fills in `The ___ is fluffy.` or hears the original single word again. The retry counts as supported practice. Turning the switch off keeps ordinary spelling feedback and revision.

Use a sentence for words that sound alike. The app compares the typed answer with the assigned spelling, so a different spelling of the same sound can be marked wrong. Parents can correct it in English history.

## Create an exercise

In the parent Library, choose **Create exercises** → **Practice** and set the subject to **English**. Under **Question types**, select **Sentence practice**. Each question asks for a complete written sentence. Selecting this type clears other formats. Selecting a standard type switches back to regular practice. For example, try “Give P4 pupils five statements about a school trip. Ask them to rewrite each as a past tense question.” Choose five as the question count.

- **Built-in AI** uses the configured provider. Select **Generate exercises**, then open the draft in Library when it finishes. Review partial drafts before deciding whether to retry.
- **Use another AI** works without a configured model. Choose **Create prompt**, expand **Prompt preview**, then **Copy prompt**. Paste it into the AI you choose. Copy the complete JSON reply back into the app and select **Review import**. If the app rejects the reply, check the language, subject, formats and count. You can correct the reply or ask the AI to try again without losing the pasted text. The app checks the response on the server and saves an imported exercise only when you choose **Save**.

Use a non-personal brief. The prompt includes what you type and the exercise settings. Remove references before using another AI. The app leaves clipboard sharing to you. Never paste names, school records or work containing personal information into an external service.

Check prompts, answers and accepted alternatives before assigning. You can correct or remove a generated question. To practise the same skill with new material, open **Progress → Answers → English history → Sentences**, expand an answer and select **Create similar exercises**. The form uses the saved target as an example and excludes the child’s response. Review the brief before generating or copying it. Choose **Assign a retry** to reuse the same question. Changes apply to future assignments. Existing assignments keep their original versions. Dictation still accepts a school word list or a photo.

## Design and evidence

The child sees one question and a primary action. Outside an active exam, tap the selected count to see the words and the child’s saved selections. Opening English setup records exposure to the list, so that round cannot establish independent delayed recall. In **Pick words to review**, standalone words share one card. Each sentence has its own card with selectable words. Typed and paper practice use the same word selection. **Clear selection** and **Select all** sit beside the count. Tap the count to collapse or expand the list without changing the selection. Typed practice waits for the child to submit each answer. Choose the same words to resume a paused draft. Completing a subset leaves the full assignment open. Feedback points to the changed letters. The parent can inspect both answers without a second mark for the revision. The English timeline spans all dates independently of the main Progress filter.

Synthetic renders of the creator, import, review and assignment screens are kept locally in the Git-ignored `artifacts/ui-review/2026-12-21/` folder. The widths are 320, 390, 768 and 1440 logical pixels.

## Implementation and compatibility

- Under `app/lib/features/tasks`, the task models, API service, repository and `english_view_model.dart` support `english_player.dart` and `english_history.dart`. The task editor, Library, assignment sheet, exercise authoring, Today, dictation setup and Progress expose those flows. The shared shell retains the guarded practice route. Both ARB files include the new labels.
- `backend/app/tasks/adaptive_spelling.py` uses the exercise worker to prepare optional examples for up to 50 distinct eligible words per saved version, including words inside sentences. Only filtered words go to the provider. The server checks that the pattern occurs in both words, the new word is outside the list and the clue has a single blank. It cannot guarantee that a clue has just one plausible answer.
- `backend/app/learning/english.py` checks spelling deterministically for the entire list. `tasks/english.py` considers the child’s last 50 recorded spelling difficulties when choosing a word. Sentence practice uses the prompts, answers and alternatives saved with the assignment. A different wording can be valid, so the server leaves it pending for parent review. Active timed papers block English practice and help.
- `backend/alembic/versions/10_english.py` adds `english_events` and its indexes to revision 9. It requires no backfill. Events preserve the actor, household, child, prompt, request key, grading context, UTC time and Hong Kong study day. Retries use the same key. Parent corrections supersede earlier assessments and history is recomputed from events. Privacy export omits private grading data and request payloads. Child deletion removes events.
- Parents generate questions on demand or import an AI response. Each assignment keeps its reviewed questions and private grading keys, so starting, resuming and marking a round require no model call. [Deployment](DEPLOYMENT.md#upgrading-older-english-packs) covers older named packs.

## Limits

- Independent delayed evidence requires at least seven days and accounts for known exposure and assistance. Choice, reordering, hints, revisions and retries cannot establish independent production. English practice does not create FSRS cards, rewards or next-review dates. Existing eligible question reviews still use FSRS.
- Resume depends on a successful pause or saved transition. Unsynced edits can be lost if the app closes. A read-aloud copy saved before cancelling assignment remains in Library.
- A generated sentence may have valid alternatives beyond those supplied. Review them before assignment and use English history to correct a judgement.
