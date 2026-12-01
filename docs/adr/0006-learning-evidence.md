# ADR 0006 · Learning evidence and review scheduling

**Status** · Adopted | **Updated** · 2026-12-01

## Published questions and assessments

Published questions have a stable item ID and immutable versions. Each version records its subject and source reference. The fresh database starts with Math, Chinese, English, Science and Other and an empty question library. Synthetic catalogue examples are test fixtures.

Store the response, assistance, response mode and freshness before returning feedback. Keep answer keys private until the relevant flow can show them. Use deterministic grading where applicable. Parent review can resolve uncertain assessments and append corrections with actor, reason and timestamp. Model suggestions remain provisional until an authorized assessment accepts or corrects them.

Scope submissions to the child and exercise. Retrying the same submission returns the original attempt. The child lock orders hints, attempts and corrections. An earlier submission for the same item prevents a later version or voluntary dictation round from counting as fresh.

## Exercise skills

Each household starts with an empty skill catalogue. For each draft, send up to 15 short labels from the same household and subject, ranked by the brief and grade, with numeric IDs for that request. The model can reuse an ID or propose a label. Parents can edit the primary and secondary labels in the existing editor. Saving registers labels by normalized spelling within the household and subject. Known child names and contact details are excluded from label input to the model.

An assignment snapshots the skill links for each published question version. Accuracy groups eligible independent results by the primary skill and links to the original answers. Secondary skills describe supporting abilities. They add no counts. Skill accuracy applies to the selected period and does not assert mastery.

## Review scheduling

Schedule recall by child and published question version. Use Py-FSRS 6.3.3 at 90% target retention with fuzzing disabled. For review-enabled items, an eligible fresh independent typed attempt or a scheduled review maps incorrect to Again and correct to Good. Assisted, paper, skipped and unassessed outcomes receive no rating.

Keep assessment revisions and their rating events append-only. Apply the effective events in UTC submission time and stable attempt ID order. Update cards in the same transaction as the attempt or correction. Reconstructing cards this way also retracts a rating when a corrected outcome becomes unassessed.

Review access follows the current assignment. A stale card requires reopening the queue. If a review receives no rating, the item can become available again on the next family-local date. Family-local dates currently use Asia/Hong_Kong. [Local verification](../IDENTITY_DEMO.md#try-parent-authored-practice-sets)
