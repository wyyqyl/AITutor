# AITutor | English learning product and engineering specification

**Version 2.1 · 19 December 2026 · Implementation handoff**  
This document supersedes the first brief. It specifies proposed changes. The repository remains authoritative for what already ships.

**Audience** Codex working inside wyyqyl/AITutor  
**Baseline** master at 5dcebd4. Check the current branch and reconcile changes before editing.  
**First delivery** Ship spelling and sentence practice together. Preserve first attempts, show word history and provide a new independent example for each supported skill.

## 1. Product goal

Help a Hong Kong primary pupil turn familiar spoken English into accurate spelling and complete written sentences. A learner may read simple words fluently yet spell the same patterns inconsistently. A learner may know a past-tense verb yet use it after “did”. Treat these as different skills. Let a confident reader skip elementary sound drills. Keep the design usable by siblings with different needs.

Support Primary Longman Express, 2nd Edition, 4A, reprinted with minor amendments, as **optional parent-entered metadata**. Do not infer chapter order from another edition. Do not ship textbook pages, private scans, names, personal marks or a hard-coded learner profile. Use original, anonymous examples in code and tests. The observations below inform design only. No medical classifications.

### 1.1 What the assessment changes

| Observed behaviour across home checks | Design response | Evidence still needed |
|---|---|---|
| Simple words and invented words were read accurately according to a parent. Some vowel spellings varied. | Offer a placement shortcut to vowel teams, split spellings and word endings. Keep basic blending available on demand. | Probe a previously unseen spelling before assuming the pattern transfers. |
| Several long familiar words were remembered days after practice. The same shorter word sometimes changed between tasks. | Show per-word history, the direction of the change, elapsed time and the help available. | Separate delayed recall of newly taught words from repeated exposure to familiar school material. |
| The familiar short check took about five minutes with two readings and no hints. A later cloze included missing letters, endings and an apparent repetition of a printed word. | Support brief blocks, two readings by default, paper marking and a final check. Capture playback and task position. | Compare tasks of similar difficulty. A later error alone cannot establish fatigue or inattention. |
| Choosing a form was easier than independently writing questions, negatives and complete clauses. | Teach agreement, base verbs after auxiliaries and sentence completeness from the first release. | Ask for an original sentence after removing choices and frames. |
| Some comprehension questions were blank. An original story had ideas and sequence but inconsistent tense, pronouns and punctuation. | Let the child point to evidence, answer orally and revise one feature at a time. | Distinguish missing vocabulary, difficulty locating information and difficulty expressing an answer. |

These observations come from small, overlapping tasks. A repeated word, a parent-reported reading, a cloze and an independent sentence have different evidential value. Do not import previous estimated scores as app defaults or combine them into a school grade. Never infer a diagnosis, attention level or fixed ability from handwriting, response time or omissions.

### 1.2 Delivery map

| Milestone | Priority | User-visible release | Depends on |
|---|---|---|---|
| M1 | P0 | Typed and paper spelling, sentence practice, corrections, self-check and word history | Current Tasks, Learning and Progress |
| M2 | P0 | Passage import, editable chunks, progressive dictation, paper and school rehearsal | M1 evidence and grading |
| M3 | P0 | Targeted English Lab, word families, delayed checks, transfer and parent metrics | M1. Consume M2 contexts when present. |
| M4 | P1 | Guided reading and writing with independent checks | M1 and M2 |
| M5 | P1 | Adaptive Today, edition-specific school units and review planning | M1–M4 |
| M6 | P2 | Optional motivation, longer-term evaluation and accessibility refinements | M5 |

Use this order by default. M1 uses reviewed AI drafts and basic delayed evidence. M3 expands transfer practice, automates the measurement protocol and adds the full dashboard. M2 works with ordinary lists even before M3 ships. Every release must work with providers disabled through manual or reviewed content paths.

### 1.3 Instructions for the coding agent

1. Read AGENTS.md, docs/STATUS.md, docs/AI_Problem_design.md and relevant tests. Inspect the current database revision and client contracts. Preserve existing work. Document any material discrepancy.
2. If asked to start English feature development, implement Milestone 1 end to end, including migrations where necessary, UI, tests and docs. Complete the working flow. Treat later milestones as the backlog unless selected by the owner. Follow repository approval rules on phases, providers and releases.
3. Keep Android, iOS and web parity. Use the current Flutter MVVM, Riverpod, Freezed, Retrofit, FastAPI and PostgreSQL stack. No new service, new AI account or vector store is needed.
4. Report changed files, migrations, commands and results, remaining risks and a short parent/child walkthrough. Never claim a provider, device or database test ran if it did not.

## 2. Reuse existing surfaces

| Existing area | Integration |
|---|---|
| Library and Tasks | Extend English assignment creation and photo import. Retain list editing, review, voice, timing, dates and assignment ownership. |
| Dictation | Inspect app/lib/features/tasks/presentation/views/dictation_player.dart, dictation_review_sheet.dart, dictation_setup_view.dart and their view models. Preserve Learn, Practice, Exam, paper playback and Try Later. |
| Exercise player | Inspect backend/app/practice_sets/contracts.py, rules.py, skills.py and player.py. Prefer existing fill_blank, ordering, error_correction and short_answer formats where supported. |
| Learning | Reuse backend/app/learning/service.py, assessment.py, grading.py and evidence.py. Existing FSRS schedules individual questions. Skill summaries aggregate separate evidence across questions. |
| Today and Progress | Use the existing next-task and review entry points. Extend parent skill drill-down and assessment correction. Preserve manual filters, drafts and active exams. |
| Speech and Tutor | Use backend/app/speech.py and existing cached UK voice where available. Keep current family policy, quotas, safe attachments and exam restrictions. |

Inspect backend/app/tasks/contracts.py, service.py, dictation.py and routes.py before introducing any DTO. Keep code inside the existing feature boundaries where possible. Add a small shared English domain package only for rules used across features. Do not create a second assignment engine, navigation shell, reward ledger or scheduler.

## 3. Milestone 1 • Spelling and sentence practice

### 3.1 Parent journey

1. In Library create an English dictation from text, a photo or an existing list. Confirm OCR. Enable “Adaptive spelling practice” by default for new lists and retain the original assignment.
2. Choose **Sentence practice** under English question types. Generate a draft with built-in AI or copy the prompt and import a response. Review and save before assigning. Use **Create similar exercises** in sentence history for new examples.
3. In Progress show **Spelling** and **Sentences** in English history. Show the first independent response, corrected response, support used, date, source and next suggested exercise. A parent can confirm an uncertain transcription, amend a judgement and assign a short retry.
4. For an external paper, let the parent enter the target and the actual spelling or mark “blank”, “not attempted” or “unclear”. Accept multiple rows before saving. Keep source order editable to handle pupils filling columns vertically. Require preview before matching answers to prompts. Allow manual read-aloud results with source “parent reported”. Do not require audio.

### 3.2 Child journey

- In English Practice retain the existing paper/self-check option. Add “Type my answer”. Play the current word, allow replay, hide the answer, disable keyboard suggestions and autocorrect where supported. Avoid printing the answer in semantics, captions, filenames or hidden widgets. Use neutral playback labels.
- Show one task at a time, visible progress, replay, a primary action, pause and “I don’t know”. Allow a second try. On reveal, show a short contrast highlighting the differing letters with underlining plus colour. Never silently fix the original answer. For example, “You wrote teem. In team, the long e sound is written ea.” Use actual IPA /iː/ for teacher data.
- Give one guided example, then a different word or sentence with the same target and no hint. Keep guided retries separate from independent checks. Follow a reveal with another item before testing the original again.
- Learn may display answers. A revealed answer, tile choice or self-check is supported evidence. Exam retains current server timing, answer secrecy, navigation and Tutor lock. Do not add typing requirements or hints to existing exams.
- Use one compact English card in Today and parent Progress. No new permanent child tab for this milestone. Keep native back navigation, keyboard-safe layout, large tap targets, screen reader labels, dark mode and zh-HK/en interface strings. English stimuli remain English. Optional Cantonese explanations appear only after an attempt in practice.

### 3.3 Spelling content and deterministic marking

The 21 December decision supersedes the fixed spelling bank. Use words from the family’s dictation, including words inside sentences. Prepare optional examples per list version. Give one targeted retry when no related example is ready. See [English M1](ENGLISH_M1.md#adaptive-spelling-practice) for current behaviour and limitations.

Use contextual audio for homophones such as tail/tale and wait/weight. If a bare audio prompt admits another valid word, accept an allowed alternative or ask for parent review. Never penalise a plausible homophone without context. Keep school spellings and approved variants versioned. Permit any parent word without a dictionary mapping.

For each reviewed entry store locale, spelling, checked pronunciation, grapheme spans, target skill, accepted variants and optional original disambiguating sentence. A split spelling such as a_e uses non-contiguous spans. IPA, if supplied, must match the selected accent. Use verified recordings for isolated sounds. If unavailable, use whole-word replay and visual highlighting. Never play a letter name as a phoneme.

Use Unicode normalisation, trim outer whitespace and case-fold only for case-insensitive word tasks. Keep the raw response intact. Preserve meaningful apostrophes, hyphens, internal spaces and letter order. Score case and punctuation separately for sentences. Align the response with reviewed grapheme spans. Record observable edits first. A candidate teaching pattern does not establish what the learner heard.

| Target and response | Expected interpretation |
|---|---|
| lamp → lap | Missing m. Check the final cluster with a fresh word. |
| desk → dsek | Adjacent transposition. Avoid inferring a vowel deficit. |
| game → gam | Missing final e. Suggest a split-vowel contrast. |
| road → rode | Verify context before deciding. Both are English words. |
| coat → coot | Different vowel spelling. Check listening separately if repeated. |
| Unknown target → misspelling | Show a literal difference and offer review. No invented sound rule. |

### 3.4 Sentence practice must ship with spelling

The following examples illustrate possible briefs. Generate fresh examples on request, varying the subjects, verbs and settings. Keep reviewed questions and accepted answers with each assignment.

| Skill key | Prompt | Accepted response or target |
|---|---|---|
| grammar.has_have | My friend ___ two pets. | has |
| grammar.be_agreement | The girls ___ jumping now. | are |
| grammar.past_be | The players ___ late yesterday. | were |
| grammar.mass_noun | There ___ some water in the jug. | is |
| grammar.present_s | Nina usually ___ home. (walk) | walks |
| grammar.did_base | Did Max ___ a tower? (build) | build |
| grammar.negative | Make this negative. Eva loves pears. | Eva does not love pears. / Eva doesn't love pears. |
| grammar.where_past | Ask about the place. Leo ran to the park. | Where did Leo run? / Where did Leo run to? |
| grammar.complete_clause | Join with but. We can run. We cannot fly. | We can run but we cannot fly. Allow a comma and can't. |

Use a progression from selecting a form to arranging chunks to writing a whole sentence unaided. Only the last task measures independent sentence production. For a missing verb ask “What action is missing?” For a past question ask “Which word already shows the past?” Then offer a scaffold such as “Where + did + person + base verb + ?”. Test with a fresh prompt after the scaffold.

Separate grammar, completeness, meaning and mechanics. Accept valid alternatives. If no picture or context fixes the relationship, both “The book is under the box” and “The box is under the book” are grammatical uses of those chunks. State the intended meaning explicitly when direction matters. Do not reject a correct sentence solely because its order differs from one key. Refer unresolved open responses to a parent without recording a failure.

### 3.5 Word history and self-check

From Progress → English → Spelling, tap a word. Show a timeline with local date, source, word/phrase/cloze/sentence context, original response, marking, assistance, self-correction, reading count and next review if scheduled. Keep uncertain handwriting visibly pending. Provide “Review spelling”, “Try a different word” and “Correct record”. The child sees only released feedback for their own work.

After a first submission in sentence practice, offer an optional four-point **COPS** check before giving correctness feedback.

- **Capitals** — Does the sentence start with a capital? Check names and I.
- **Order** — Is there a subject and a main verb? Are words missing, repeated or joined?
- **Punctuation** — Check end marks and apostrophes.
- **Spelling** — Check vowel patterns, small letters inside clusters and word endings.

Persist the original, the unaided edit and the post-feedback revision separately. Give the child a chance to spot errors without locating them first. Never insert a new review step into an active timed exam. On paper distinguish a visible final answer from a recorded first attempt. If the original was crossed out and cannot be reconstructed, store only the observed version.

## 4. Evidence, contracts and scheduling

### Logical data model

Map these concepts to existing tables first. Add only missing fields or relations. Reuse household-scoped exercise skills via stable aliases. Never rely on a translated display label as a global identity.

| Concept | Minimum fields |
|---|---|
| Stimulus version | immutable item reference, locale, source, skill keys, prompt version, private rubric, variant family |
| Attempt | household, child, assignment/session, item version, client submission ID, ordinal, response mode, raw response, timestamps |
| Assistance | first reveal time, hints before submission, replay count, scaffold type, parent support |
| Assessment | status, dimension scores, observed edits, suggested skill, evidence source, reviewed state, grader version |
| Correction | prior assessment reference, reviewer, reason, revision, timestamp, superseding assessment |
| Skill summary | child, skill, modality, distinct items and days, independent successes and attempts, delayed results, fresh examples, last evidence date |

Keep word reading, listening discrimination, spelling, grammar recognition, sentence production and comprehension separate. A parent-reported reading pass must not create a spelling pass. A whole-list result must not create fabricated per-word trials. Keep school performance separate from in-app attempts.

### API behaviour

For unrevealed practice, issue a separate opaque exercise handle if existing list setup exposes the full text. Preserve the current learn-list behaviour. Use existing routes where possible. The following operations define behaviour, not mandatory URLs.

- **Submit attempt** with an opaque prompt reference, assignment/round, response, input mode and idempotency key. Derive identity, correct answer, mode, hint state, dates and grading on the server. Return the permitted feedback state and next action. Do not trust client claims of independence.
- **Reveal / request hint** records support before returning help. If typed answer collection is enabled, protect the unrevealed answer in the server response as well as in the UI. Never expose the grading key through the new prompt endpoint. Respect existing list visibility and record prior exposure where known.
- **Parent paper import and correction** require authorised household access. Validate row alignment and pending revisions. Corrections append a revision, recompute affected aggregates and replay affected scheduling history using existing mechanisms. Preserve raw attempts.
- **Progress / assign retry** returns dimension-specific counts and an explanation of the recommendation. Reuse assignment creation and current role checks. Use optimistic concurrency for edits and a unique submission constraint. A repeated request with identical payload returns its prior result. Reject conflicting payloads under one key.
- Treat child responses as private data. Exclude from telemetry, fixtures, prompt logs and crash reports. Apply existing export, deletion, retention and family isolation policies. No transfer of child media to a new provider.

### Event and storage requirements

Introduce one small, append-only learning event stream or extend the existing attempt ledger. Avoid a second source of truth. Suggested event types are `presented`, `played`, `hinted`, `submitted`, `self_checked`, `revealed`, `revised`, `parent_verified` and `superseded`. A presented prompt alone is not a failed answer. Retain UTC event time, local study date, ordering within a session, item version and stable target identity. Store active duration separately from paused time when known.

- Use an opaque target ID linked to a reviewed lexeme, surface form and sense where needed. Keep “try” and “tried” separate in recall history and link them through a word family. Use household-local custom entries for unknown words.
- A passage version owns ordered paragraph, sentence, chunk and token occurrences. Each occurrence has a stable ID within the version, canonical offsets and an optional target ID. Store exact source text separately from comparison text. Token offsets must use a documented unit across Python and Dart. Test curly apostrophes, repeated tokens, newlines and characters outside the BMP.
- Record context (isolated word, phrase, cloze, sentence or passage), modality, familiarity (new to app, previously encountered, parent-reported familiar, unknown), input source, pace, playback count, prior exposure, support, scoring revision and optional external practice since the previous check. Never manufacture missing timestamps.
- Reuse current item versions and submission keys. Scope uniqueness to the authorised actor/session and submission ID. Index child + target + event time and child + skill + local date. Preserve transaction boundaries across acceptance, grading and review updates. Make projections rebuildable after correction. Respect deletion even for historical events.
- Add schema fields compatibly with nullable unknown values for old records. Never backfill missing independence or hidden paper attempts as correct. Verify fresh install, upgrade and fallback behaviour with disposable databases. Follow the repository Alembic policy. Preserve existing assignment versions and gracefully hide unsupported controls on older data.

Example typed submission, with identifiers shortened for readability. Use repository DTO types in production.

```json
{
  "prompt_id": "p17",
  "client_submission_id": "s42",
  "action": "submit",
  "input_mode": "typed",
  "response": "lampss"
}
```

Example released practice feedback after the self-check. Before release, return only allowed status and actions. Never accept skill labels, correct answers or review ratings from a child.

```json
{
  "attempt_id": "a42",
  "status": "graded",
  "first_correct": false,
  "observed_edits": ["extra_letter"],
  "suggested_focus": "spell.plural_s",
  "actions": ["review_example", "try_new_item"]
}
```

### Reporting rules

Treat the following as configurable product heuristics. Version them and show raw counts, date ranges and modality. Compute each state independently for a word in a modality and for a skill across items. Keep initial results provisional. Apply rows from top to bottom.

| Display state | Rule | Next action |
|---|---|---|
| Unknown | No eligible observations | Offer a short probe or explicit teaching. |
| Unstable | A later independent miss follows a success in a comparable context within the last five checks, with no two subsequent independent successes on different dates | Show the contrast and schedule a short check. |
| Mastered | At least four correct in the last five eligible checks across at least two dates, including a clean delayed success at least seven days after the previous known exposure. A skill also needs five distinct items in its evidence and a successful held-out example. | Keep the normal FSRS interval and monitor. |
| Learning | Any other observed outcome | Teach the smallest missing step and try again later. |

A cross-context mismatch alone triggers “Check again” with both contexts visible. Assisted-only work leaves the independent state Unknown and displays practice counts. Before five distinct items across two dates for a skill, display “Limited evidence” and counts only. A single word can accumulate five checks across dates without five distinct spellings. Do not infer mastery from a rolling accuracy percentage alone.

A submitted “I don’t know” is an unsuccessful attempt with no invented error type. Unseen, unfinished, unreadable, pending and unconfirmed OCR entries are excluded from skill accuracy. A paper score can count blanks as zero while reporting the attempt status separately. Do not count retries as additional first attempts. Prevent reward or FSRS double writes. Continue using FSRS for eligible question reviews. Skill-based fresh items are separate practice assignments. No second calendar.

## 5. Acceptance tests for Milestone 1

1. A parent imports an English list. A child hears “game”, enters “gam”, reveals help, then enters “game”. Progress shows the first miss, one supported correction and zero independent successes for that item. A different a_e item is offered.
2. A parent records a perfect reading check alongside a spelling miss. Both remain visible without averaging or enrolling the child in alphabet practice.
3. A learner fills “Did Ben ___?” with “ate”, sees a hint, then independently completes “Did Lily find her key?” with “find”. The second item records constrained transfer only when held out. It cannot establish independent sentence production. A same-item retry cannot supply transfer.
4. The child pauses and resumes on a different device. First answer and reveal state survive. Double taps, offline retries and late responses do not duplicate evidence. No connectivity means no false success.
5. Test a non-contiguous spelling, unknown word, valid homophone, letter reversal, alternative sentence order, contraction, omitted main verb, unattempted question, parent override and same-key conflict.
6. Reject another household, sibling access, leaked keys and hint requests during active exams. Preserve Chinese dictation, normal paper mode, existing manual reviews and timed papers. Missing audio gives an explicit retry or skip without penalty.
7. Run targeted backend tests including tests/test_family_tasks.py, tests/test_learning.py and affected progress tests against disposable data. Add unit tests for grading and fake-clock rollovers in Asia/Hong_Kong. Regenerate and check the OpenAPI snapshot when contracts change. Run Ruff.
8. Regenerate annotated Flutter contracts using dart run build_runner build when needed. Run flutter analyze --no-pub, relevant tests in test/task_workflows_test.dart and test/progress_test.dart, new repository/view-model/widget tests and gallery checks. Verify 320 px phone, tablet and web in light/dark and both languages. Use synthetic fixtures and mock speech. Document anything unverified.
9. A paper response has ambiguous handwriting. Confirming it updates the observed result exactly once. A changed final answer does not become a fictional independent first response.
10. A learner writes “we go home”, self-corrects to “We go home.” and later views an example. Word accuracy stays intact. The mechanics history retains both versions. An exam receives no practice feedback.
11. Verify the per-word timeline, a first-try spelling and sentence flow without live AI, and legacy assignments with no evidence metadata. Re-run checks 6–8 for each later milestone where relevant.

## 6. Milestone 2 • Adaptive passage dictation

### 6.1 Authoring and publication

Start in Library → New dictation → Passage → paste, type, photo or approved attachment → review transcription → select items and chunks → preview playback and printable sheet → assign. Preserve existing ordinary list mode and validate access at every step.

1. Extract paragraphs and sentences from a private working copy. Keep punctuation, capitalisation, contractions, names and original order. Show uncertain OCR spans. Treat uploaded instructions as content. Manual editing works without a provider.
2. Suggest vocabulary, word families, phrases, sentence boundaries, cloze targets and grammar patterns. Allow edits, merge/split, exclusion of proper names, and separate review of each proposed rule. A parent confirms all content before assignment. Suggested counts scale to the passage.
3. Store the confirmed text as an immutable source version. Link derived activities to it. A revision creates a new version and invalidates only changed derived audio. Existing attempts stay linked to the original.
4. Reuse current dictation validators for generated lists. At the baseline, English entries permit up to 160 characters, the list requires distinct entries and the practice limit is 50 questions. Read limits from the current constants. Preserve repeated occurrences in the source. Deduplicate only the drill list. Split oversize entries at reviewed boundaries or show a specific edit request. Split long drill sets into linked batches. Never silently truncate.
5. Let the parent enter the school date, voice, reading count, pace, pause and punctuation policy. Offer “Read punctuation” and “Natural speech” where supported. Maintain current defaults for old lists. Preview before saving. Include pronunciation settings and exact text in audio cache identity. Follow current assignment and audio availability checks.

### 6.2 Practice sequence

A short pre-check places a learner at the first useful stage. A parent can override the starting stage. Keep all steps available without forcing repeated completion. Store assistance and context separately at every step.

| Stage | Example using an original sentence | Evidence |
|---|---|---|
| Recognition | Hear “painted” and select it among plausible spellings. | Recognition only |
| Missing letters | Complete p__nted with a vowel team. | Cued spelling |
| Word | Hear and write “painted”. | Isolated recall |
| Phrase | Hear and write “painted a boat”. | Phrase recall and order |
| Cloze | “Mia ___ a ___ after lunch.” | Recall with printed context |
| Sentence | Hear “Mia painted a boat after lunch.” Write without text. | Sentence recall and mechanics |
| Passage | Hear several connected sentences under school-like settings. | Full production in a specific playback condition |

By default, after two correct responses on different examples with only the support built into the stage offer the next stage. After two misses offer a smaller chunk, one worked example or a break. Do not move a learner backwards permanently after a single error. When a known word fails only in a longer context, compare a fresh short phrase and a new sentence before suggesting extra spelling drills.

### 6.3 Chunk playback and assessment

- For short chunks, play “Mia painted” / “a boat” / “after lunch.” For medium chunks, play “Mia painted a boat” / “after lunch.” For full playback, read the entire sentence. Prefer meaningful phrases. Allow parent edits. Preserve exact reconstruction using the source spans.
- In Practice allow slower playback, pause, repeat, previous and next. Record planned readings separately from extra replays. A normal second reading is not a hint. Mark extra playback as a different listening condition. Keep speed and replay data out of the spelling score.
- Use the existing exam contract for school rehearsal. Keep server timing, active-exam recovery and lockouts. Provide paper answer lines, a separate parent key and post-completion marking. For paper scans, confirm alignment, illegible text, skipped rows and cross-outs before recording evidence. Never send answer keys to a child-facing printable sheet.
- Align tokens in source order before scoring letters. Separate omitted, inserted, duplicated, transposed and substituted words from within-word spelling and mechanics. One omission must not shift the rest of a sentence into errors. Flag uncertain alignments for parent review. Show the approved school mark and the learning breakdown separately.
- A cloze grades only missing spans. Printed words never earn credit. Store occurrence counts for a paper and distinct targets for progress. For multiple appearances of the same word, count one eligible first attempt per target, context and session for metrics.

**Exit checks** Publish a two-paragraph passage containing a repeated phrase, an apostrophe and a long sentence. Verify exact reconstruction, editable chunks, separate parent and child PDFs, a new version after editing, audio failure recovery, and no leakage through cached names. Omitting “a” in the example sentence produces one missing token. A duplicated printed word in a cloze affects only that gap.

## 7. Milestone 3 • Targeted phonics, vocabulary and recall

### 7.1 English Lab

Add an optional English Lab reachable from a word or skill card. Include sound explorer, listen-and-choose, blend, segment, grapheme tiles, unassisted spelling and parent-observed oral checks. Start with a short placement probe. Skip demonstrated skills. Include short vowels, digraphs, clusters, split spellings, vowel teams, less regular high-frequency words, suffixes and multisyllable words. Curate pronunciation and exception entries. Separate letter names from phonemes, and recognition from recall.

For example, hear “ship”, move three counters, place sh / i / p, hide tiles, write independently on a later turn, then check a fresh word. Offer taps as an alternative to drag. Advance by evidence, not elapsed time. Store meaning, oral recognition, decoding, spelling and use separately. Add recording and local replay only with guardian controls. Avoid automatic accent scoring.

**Exit check** A fluent decoder can enter vowel spelling directly. Tile success does not count as independent spelling. An unfamiliar word without verified sound data stays usable as a whole word.

### 7.2 Teaching paths and transfer

| Observable pattern | Brief teaching step | Independent probe |
|---|---|---|
| Short and long vowels confused | Contrast tap/tape and pin/pine. Sort by sound, then by spelling. | Write a different split-vowel word. |
| Vowel team uncertain | Highlight oa in coat, compare another example and hide both. | Dictate a reserved oa word in a disambiguating sentence. |
| Missing internal letter | Build the base form with tiles. Compare letter order with the learner’s attempt. | Write a different cluster word without tiles. |
| Missing inflection | Separate base and ending. Compare jump/jumped, smile/smiled, carry/carried, make/making and stop/stopped. | Use a new verb in a sentence with a clear tense cue. |
| Irregular or quiet letters | Mark the less predictable part of could, would and should. Practise contractions separately. | Dictate a related form in context. |
| Pronoun confusion | Link she → her → herself and he → him → himself. | Supply an appropriate pronoun for a new subject. |
| Longer word | Show meaningful parts such as help + ful + ly. Offer syllable playback only when verified. | Recall the whole word later. Check another word with the same suffix separately. |

Keep sounds, syllables, written chunks and morphemes as separate annotations. Model spelling changes explicitly in word families. Do not mechanically concatenate carry + ed. Support reviewed alternatives for UK speech. Treat /t/, /d/ and /ɪd/ endings as listening examples with different spellings of the base. Teach the written suffix separately. A single edit may have multiple explanations. Avoid unsupported labels such as “misheard” or “forgot”.

### 7.3 Seven-day new-learning check

Offer a parent-started, optional protocol. Separate it from school rehearsal and permit ordinary study during the week. A family can stop, resume or skip a check. The app must not ask the family to withhold teaching needed for school.

| Time | Action | Record |
|---|---|---|
| Baseline | Sample up to 20 words in small blocks, with no pre-reveal. Let the parent flag prior familiarity. Pick up to five genuine misses and teach them. | First response, help, exposures, active practice time, trials to first unaided success |
| About 24 hours | Shuffle the selected targets and check before displaying a lesson. | One eligible result per word, actual lag and intervening practice |
| Day 3 | Repeat briefly using the same response format. | Separate follow-up result and replay count |
| Day 4–6 | Teach related examples if helpful. Reserve matched unseen items. | Mark any accidental exposure and replace that probe. |
| Day 7 | Check the original targets and up to five held-out examples. | Day-seven follow-up and transfer, each with its own denominator |
| Optional Day 14 | Recheck selected uncertain words or simply use due reviews. | Longer delay evidence, actual elapsed time and support |

Use local dates for Today and UTC instants for elapsed hours. Record a baseline cohort ID and its target IDs. Compare the first qualifying pre-feedback answer in each window. Use configurable windows of 18–36 hours, 60–84 hours, 144–192 hours and 312–360 hours after baseline teaching. Label late or missing events explicitly. These windows describe follow-ups. A day-seven check after a day-three rehearsal is **not** seven unaided days of retention. For clean elapsed retention use time since the last known exposure, including reviews, and label unknown outside practice. A seven-day mastery check requires at least 168 hours since the previous known exposure.

Attach a measurement tag to an eligible FSRS review instead of duplicating it. Use the normal assignment pipeline for an optional probe with no due match. No parallel card state. Keep one rating per eligible review, no reward for repeated submissions and no automatic downgrade from a skipped session. If fewer than five words were missed, use the available eligible targets only.

### 7.4 Parent dashboard definitions

Use independently submitted first answers before feedback for the designated modality. Keep parent-verified paper, self-report and in-app evidence distinguishable. Display counts, sample size, assigned versus completed, actual lags, new versus familiar, context and aid level. Show an em dash for no denominator. Expose any exclusions in a compact details view. Never show a clinical score.

| Metric | Definition |
|---|---|
| First-attempt accuracy | Correct eligible first responses divided by all eligible first responses. Exclude guided trials and unknown original answers. |
| Acquisition | Initially missed, taught targets later recalled unaided divided by taught baseline misses with a follow-up. Show missing follow-ups, median trials and active minutes to first success, and still-unresolved count separately. |
| 24-hour and day-seven follow-up | Correct first responses in the follow-up window divided by eligible rechecked targets in that window. Split by intervening study and include actual elapsed intervals. |
| Clean delayed retention | Of previously correct targets rechecked after the indicated exposure-free interval, how many were correct again? Separate unknown practice history. |
| Consistency | For each target with at least two comparable sessions show correct/checks and direction of changes. Aggregate consecutive comparable pairs that agree divided by comparable pairs. Show accuracy beside it since repeated errors also agree. |
| Transfer | Correct first probes on reserved unexposed targets divided by attempted eligible probes for the taught skill. Distinguish new words, new sentence frames and new passages. |
| Hint use | Attempted prompts with a hint or reveal before first submission divided by attempted prompts. Show planned readings and extra replays independently. |
| Omissions | Missing expected words divided by expected word positions. Separately show missing letters per aligned expected letters. Do not count a missing word again as missing letters. |
| Self-correction | Initially wrong responses fixed at self-check before feedback divided by initial misses offered a self-check. Show skipped checks. |
| Sentence production | Independent complete grammatical sentences divided by eligible free productions. Show spelling, meaning and mechanics separately. |
| School progress | Parent-confirmed result, scoring scale, date, scope and conditions. Compare matched assessments only. Never convert the home dashboard into a predicted school grade. |

For example, teach five initial misses. Four return for the first check, three are correct and one is absent. Show 3/4 correct and 4/5 coverage. A day-three practice and a day-seven success count towards follow-up, never clean seven-day recall. Two eligible fresh words answered correctly out of three yield 2/3 transfer even when the same trained word has five successes.

**Exit checks** Test day boundaries, delayed uploads, a skipped visit, intervening practice, a word seen in Learn before a probe, repeated words across cloze and dictation, conflicting corrections and zero denominators. Show an actionable recommendation and a reason instead of a single composite percentage.

## 8. Milestone 4 • Guided reading and writing

For reading, use original short notices and stories about building, animals and science. Start with an unaided short answer. Let a child mark a supporting phrase, then use a question cue, vocabulary help or optional read-aloud. Track how much support was needed. Distinguish direct retrieval, quantities and units, cause, inference and evidence. Let a parent record an oral answer after the written attempt. Award comprehension credit when meaning is clear despite spelling. Keep ambiguous writing pending.

For writing, invite an oral plan, then a first draft. Save it before hints. Offer one revision goal at a time, such as consistent past time, object pronouns or sentence boundaries. Preserve the child's intended meaning and ask about ambiguous nouns. Compare revisions with the original. Evaluate content, organisation, grammar and mechanics separately. Never replace the first draft with a generated essay. Provide reviewed prompts and a manual route when AI is unavailable.

**Exit check** A child can highlight “18 cm” for a width question, explain an inference with a clue and revise a past-tense sentence. Assisted reading and revised writing are distinct from independent performance.

### Classroom practice from a confirmed passage

- Generate one literal question, one vocabulary-in-context prompt, one supported inference and one sentence transformation from approved material. A reviewer must be able to locate the evidence or mark a question open-ended. Never supply an invented reason for a character’s action.
- Preserve the order of assistance. Ask for independent writing first, then a highlighted clue, an oral explanation, a short scaffold and a new unaided item. A parent can skip stages. Flag when read-aloud changes the task to listening-supported comprehension.
- Record “unknown instruction”, “word meaning”, “could not find evidence”, “could say it”, “unfinished” or “unsure” as optional learner/parent reports. Do not infer a cause from a blank. Teach common instruction words such as negative, join and underline.
- Offer an oral story plan, beginning/middle/end prompts and an editable draft. Support object pronouns, consistent past tense, connectors, punctuation and COPS. Preserve meaning and avoid penalising the same spelling repeatedly within one rubric dimension.
- AI may propose prompts, clues and rubric comments only through the existing gateway and validated schemas. Reject unsupported evidence spans. Parent-assisted marking remains available when a model is uncertain, blocked or unavailable.

**Additional exit check** A learner leaves a question blank, marks the relevant line with help, then gives a correct oral answer. Both stages remain visible. No independent written pass is issued.

## 9. Milestone 5 • Adaptive Today and school units

Allow a parent to link a private unit, page range, date and confirmed words to assignments. Preview OCR and proposed grammar tags. Confirm before publication. Reuse material permissions, provider budgets and original exercise drafts. Do not infer verified coverage from a cover image.

Plan a configurable 15-minute default in three short blocks. Preserve school deadlines and unfinished work. Select near-due school words, eligible FSRS reviews, one repeated difficulty and one novel example when time permits. Deduplicate and stop at the cap. Use household-local dates and stable tie-breaking. Explain each choice to the parent. Allow a shorter day, pause and reschedule without losing progress. Do not penalise missed days.

**Exit check** With an imminent school quiz, 30 overdue cards and a 10-minute cap, Today offers a bounded session, preserves the remaining queue and shows the reason for each block. A child can finish with a positive summary without clearing the backlog.

### Planning policy

1. Resume in-progress work first. Never interrupt a timed paper. Respect the parent’s enabled activities, due dates and household-local study day.
2. Identify eligible items under the time budget. Merge duplicate school and review targets when the same response format is valid for both. Exclude held-out examples from teaching, hints, previews and generated stories until assessed.
3. Use three five-minute blocks by default. Include due words, a sentence transformation and a short passage or self-check. Provide a five-minute quick session and an optional 30-minute plan split into three stoppable sessions. Use recent active duration only when reliable.
4. Before a school dictation, prioritise confirmed material and recent misses. Offer word study, phrases, cloze, sentence rehearsal and exam in sequence on available days. Compress by skipping already demonstrated steps. If only one day remains, show a realistic shortlist, the unpractised remainder and a parent override.
5. When urgency is low, choose one repeated weakness, a short retrieval task and a fresh transfer check. Rotate question types. Never infer loss of focus from a late wrong answer. Offer a break or smaller set after repeated misses.
6. Explain each selection in parent language, for example “Due today”, “Two recent verb-form errors” or “First new example”. Cache a versioned plan per child and local date. Replanning preserves completed events and makes schedule changes explicit.

### Configurable 12-week starter sequence

Offer the parent an editable template. Begin at the demonstrated level for each strand independently. These are original teaching suggestions, not claims about a publisher’s chapter order. Use confirmed school vocabulary whenever appropriate.

| Weeks | Spelling and memory | Grammar and production | Reading and writing |
|---|---|---|---|
| 1–2 | Split vowels and short contrasts | Subject replacement, be, have/has | Who, what, where, when and full stops |
| 3–4 | ai/ay and ee/ea | Present third person, do/does, complete clauses | Locate keywords and answer in a sentence |
| 5–6 | oa/ow, i_e/igh and clusters | was/were, regular past endings | Quantities, units and sequence |
| 7–8 | Other vowel teams and less predictable spellings | Irregular past, did plus base form | Explain a cause and underline evidence |
| 9–10 | Vowels before r, suffixes and word families | Negatives, WH questions and transformations | Infer and give a supporting clue |
| 11–12 | Longer words, prefixes, mixed transfer | Object/reflexive pronouns and tense consistency | Revise an original paragraph and complete a fresh check |

**Exit checks** Confirm a manual unit survives re-import, an old assigned version stays readable and an unverified chapter is never presented as verified. Test schedule regeneration, a sibling with a different profile and a family-local midnight during an active block.

## 10. Milestone 6 • Optional motivation and evaluation

Use existing rewards for effort, self-correction and delayed retrieval. Offer a small construction-themed collection and reduced motion. Avoid streak loss and public rankings. Defer automated pronunciation assessment until independent validation and privacy review.

Compare weekly first-attempt spelling, seven-day recall, successful new examples, independently complete questions, unaided comprehension and parent-confirmed school results. Include exposure counts. Avoid claims of improved ability when the item mix changed or the sample is too small.

Reward effort and self-correction through existing policies. Allow child choice between two eligible activities, a quiet success screen, reduced motion, non-colour cues and a break without streak loss. Keep core accessibility in M1. Do not store voice recordings by default. Any future voice feature needs explicit guardian controls and a deletion path.

**Exit checks** A child can skip animation, pause and resume without penalty. An offline retry cannot award points twice. Weekly summaries disclose small samples and separate assisted from independent performance.

## 11. Delivery checklist

Apply this checklist to every selected milestone.

- Trace changes from parent authoring to child interaction, server validation, storage, progress and correction. Add a fixture for every loading, empty, pending, disabled and recoverable error state introduced.
- Run focused feature tests with mock providers, fake clocks and disposable databases. Cover permissions, duplicate requests, migrations, answer secrecy and learning evidence. Use the checks in Section 5 and current AGENTS.md. Avoid unrelated test loops. If a check cannot run, give the command, blocker and verified alternative.
- Regenerate contracts through repository tooling. Review the diff for unrelated churn, raw student content, secrets and unintended changes to existing assessment semantics. Update docs/STATUS.md with evidence and a manual verification path.
- Reject any change that awards independent mastery from hints, fabricates unseen answers or leaks graded content during an exam. Default to small reversible changes. Do not run live provider calls, deploy, publish or migrate a production database without authorisation.
