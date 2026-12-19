# Family tutor interface review

## 21 December 2026 update

The follow-up to `f723f8d` uses a shared indigo selection colour, a bounded workspace, clearer navigation and centred dialogs. Short choices stay near the centre of the screen. Longer dialogs scroll within the available space. Sign-in, settings, family access, Library, assignment, Today, Progress, practice, exams, dictation, English, Tutor and Characters use the shared controls.

Library groups search and filters together. **Create exercises** offers Practice, Exam paper and Dictation. **Sentence practice** appears under **Question types** for English Practice. It uses a dedicated writing and revision flow, so it is selected on its own. Parents can generate or import exercises and inspect one question at a time. [Walkthrough](ENGLISH_M1.md#create-an-exercise)

Today opens each assignment from its card. Every task in the selected filter is visible, with completed tasks grouped last. In the exercise editor, **Retry all audio** queues only failed recordings for that exercise. English dictation shares word selection and playback controls across **Practice** and **Type my answers**. The count and **Select all** or **Clear selection** sit directly above the words. The list starts collapsed. Tap the count to open or close it outside an active exam. **Pick words to review** wraps standalone words together in one card and keeps each sentence with its own choices. Typed spelling uses the same progress and settings header, with manual submission so children can finish typing. Library shows the names of assigned children on each activity and updates the row after assignment. The Assign button appears only when an eligible child remains. **Assign to** and the child choices share a line and wrap when necessary. The Assignments tab handles date changes, moves and removals. Library keeps assignment, availability and deletion together, below the title on phones and to its right on wide screens. Delete still requires confirmation. The editor aligns the question number with the navigation arrows and keeps removal at the right. Settings uses EN and 中文 with full accessible names.

In the parent’s **Answers** view, **English history** sits beside **Mistake notebook**. Spelling and Sentences share a history dialog labelled **All dates**. The Spelling tab also supports adding paper and reading results.

Current synthetic captures are local to `artifacts/ui-review/2026-12-21/` and ignored by Git. Look for `sentences-390.png`, `import-768.png`, `editor-1440.png`, `practice-320.png`, `collapsed-320.png`, `review-picker-320.png` and `typed-options-768.png`. The December 19 notes below describe the earlier review and its local captures.

## 19 December 2026 review · Flutter · baseline `5dcebd4`

## Decision

Use **Quiet focus**. Give children one visible next step and give parents a reason to act alongside the evidence. Keep the assignment count from **Guided journey**. Children can choose another activity without following a numbered sequence. A selected child, date range and named action carry more information than a second dashboard title.

### Audit and prototype comparison

The baseline phone renders showed filters before the first task, three competing playback and movement buttons, and pending work occupying the space where a parent could see results. Voice and speed took up space on every setup. Tutor repeated the attachment choices already in the composer. A parent needed to change the selected metric before opening a recorded answer.

The prototype sheet uses the same synthetic data at 390 × 844. A is above B. These isolated Flutter controls exercised text entry and action destinations. They did not grade answers. The middle column reserves 310 dp for a keyboard. The typed interaction is a design study. The existing list player still uses paper.

| Surface | A · Quiet focus | B · Guided journey |
| --- | --- | --- |
| Today | One tap from the task to the next screen. The title and action appear first. | Also one tap. A visible count helps orientation. Numbering implies a required order. |
| Dictation | Replay, answer and check follow reading order. The button leaves more room for retry feedback above the inset. | All controls fit. The extra step indicator repeats position and moves the action down. |
| Progress | Sam stays visible with a direct review action and recent answers. | The queue and detail pane expose more context but place the answer action lower on the phone. |

These are layout observations and design judgments. No children or parents took part in usability testing.

## Shared system

- Material 3 uses Nunito with Chinese fallbacks, tabular measures, slate text, teal actions and a neutral canvas. Light canvas, surface and primary are `#F6F8FA`, `#FFFFFF` and `#006A64`. Dark equivalents are `#101920`, `#19252F` and `#71DFD0`.
- [Theme and panels](../app/lib/core/ui/design.dart), [statistics](../app/lib/core/ui/stat_card.dart), [workspace content](../app/lib/core/ui/workspace_content.dart) and the [question navigator](../app/lib/core/ui/question_navigator.dart) share hierarchy and interaction sizes. Related rows use dividers. Main gutters are 16 or 24 dp. Primary controls have a 48 dp minimum target.
- The [workspace shell](../app/lib/core/navigation/workspace_shell.dart) uses bottom navigation on phones and rails from 600 dp, with the wide layout from 1024 dp. Tutor measures its remaining width against 900 dp. Enlarged non-horizontal navigation uses icons with tooltips and semantic labels when labels would crowd out content.
- Assignment counts reflect the selected list. The API does not expose partial question counts on Today. **Open practice** goes directly to the existing player and its saved state. **Set up dictation** retains word and mode choices. No inferred completion, new grading or English milestone was introduced.

## Route and flow coverage

| Existing route | Design and checks | Render |
| --- | --- | --- |
| `/identity`, `/identity/settings`, `/identity/settings/parents`, `/identity/settings/children/:childId` | Bounded sign-in form, grouped family, learning and display controls. Pairing, parent PIN, profile access and role switching retain their guards. | Sign-in · Settings |
| `/today`, `/today/progress` | Lead task, all remaining rows and a completed section, visible without expanding groups. Filters, Reviews, progress and Pending remain available. Empty and finished states have distinct actions. | Empty · Finished · Offline · After retry |
| `/today/dictation` | Selected count, collapsible long lists and round settings. Practice prioritises play and self-check, with pause, resume and exit. Timed confirmation and forward-only rules remain. | Setup · Paused · zh-HK |
| `/today/practice` | Stable action area, tap or drag ordering with Undo, collapsible passage and wide split view. Failed saves offer keep editing or explicit discard. Timed flags and review remain. | Practice · Typed draft |
| `/progress`, `/progress/detail` | Learner and date controls precede a due subject and recent answers. Detail keeps the learner visible. Pending, corrections, mistakes and skill follow-up remain available. | Review · Result · Tablet |
| `/library`, `/library/assignments` | Search by title, secondary filters and one Create control. Review the activity, eligible recipients and date together. Success links to assignments for the first selected child. Back restores the list. | Library · Assignment |
| `/library/exercise`, `/library/paper` | Compact editor, text and photo input, preview, retries and existing unsaved-change checks. The worksheet shares navigation and theme. | Create |
| `/tutor` | Active conversation first, mobile drawer or inline history, one attachment menu with preview and removal. Draft and exam restrictions retained. | Chat · History |
| `/characters` | Named lookup field, voice and language choices, listening, tracing and recall. Existing privacy guidance and exam restrictions remain. | Lookup |

### Fixture paths

Counts start on the named screen with the intended child selected. They count control taps, excluding typing and scrolling. Baseline counts follow the original gallery paths. The redesigned paths were exercised with synthetic fixtures.

| From → outcome | Before | After | Current path |
| --- | ---: | ---: | --- |
| Today → assigned practice | 1 | 1 | Open practice |
| Today → first word of new paper practice | 3 | 3 | Set up dictation → Practice → Start practice |
| Today → timed paper | 2 | 2 | Open timed paper → confirm |
| Progress → recorded result | 2 | 1 | Market maths |
| Progress → questions due | 2 | 1 | Review questions |
| Progress → skill follow-up | 3 | 3 | Accuracy → skill → Create similar exercises |
| Saved Library item → dated assignment | 6 | 6 | Assign → child → Set date → input mode → OK → Assign. All assignments adds one tap. |
| Mobile Tutor → history | 1 | 1 | Show conversations |
| Empty Tutor → attachment source | 1 | 2 | Add an attachment → source. This removes three repeated controls. |

## Render and verification record

The original comparison covered Today, paper dictation and Progress at 390 × 844 and 1440 × 900 in both light and dark themes. The household and all learning records were synthetic.

Inspection prompted changes to the 320 dp layout at 200% text, Settings alignment and question-number target. The keyboard capture uses an inset. Its blank lower region is reserved for the system keyboard. The desktop test host reports typed playback unavailable. Paper playback used a mock.

- `flutter analyze --no-pub` passed. The 97 tests in the focused gallery, task workflows, practice player, progress, identity routes and task filters suites passed across the initial and targeted follow-up runs. Six affected practice and authoring cases passed again after the question control changed.
- Flutter Android target-size and accessibility-label checks passed on 12 phone states in the temporary gallery harness. Calculated light/dark contrast ratios were 14.53/14.29 for body text on surfaces, 6.58/9.14 for supporting text, 6.47/8.28 for primary button text and 4.23/6.30 for input outlines.
- The shared reading view uses the last blank line in the published prompt to separate a passage. A manually authored multi-paragraph question can also use that layout. The server receives the original question identifiers and answers.
- These are Flutter widget renders and fixture checks. Physical audio, keyboards, screen readers, browser history, release builds, real sign-in and live providers were outside this pass. No deployment or publication.
