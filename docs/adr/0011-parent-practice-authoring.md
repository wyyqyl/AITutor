# ADR 0011 · Parent practice authoring

**Status** · Implemented | **Date** · 2026-11-26

The household task library is the primary authoring and assignment workflow. It uses the same publication and grading rules. Sample draft generation was removed. [Household tasks and dictation](0013-household-tasks-and-dictation.md)

## Publication and evidence

A parent drafts a short set for one child and one core subject. Choice questions cover custom topics, including maths concepts, under a general practice skill for their subject. Arithmetic uses server-rendered operations and verified keys. The server checks structure, grade, skill and source quotes. The parent checks the suggested choice key, reviews questions one at a time, and approves a version. Approval freezes the questions and keys.

Assignment adds the set to the child’s Daily plan draft within the existing practice allowance. The child opens the set through the approved Today plan. A saved answer uses the shared exercise, grading and evidence path. The answer key stays private until the child has submitted that question. A partially completed set resumes at its first unanswered question. Marking the task done requires independent typed evidence for every question. The practice set, item versions and their recorded attempts follow the child’s export and deletion lifecycle.

## Provider and source handling

Parent authoring uses LiteLLM's async Python SDK for one bounded request to the gateway configured in `backend/.env`. The parent types a general curriculum brief and the model chooses the best matching core subject. The screen asks for fictional examples and the server rejects known child aliases, identifiers, contact details and common references to attached schoolwork. The request carries the brief and language. Child profile data, grade, activity history and school uploads stay local. The temporary brief is not stored with the draft or included in request logs. A keyed request fingerprint supports retries. The previous catalogue-ID request format remains accepted. [Deployment guide](../DEPLOYMENT.md#enable-parent-practice-drafting)

The local material path uses scoped approved sentences or equations and keeps the source revision and checked quotes. A generation lease and request key guard concurrent and repeated submissions. Parents can generate and retry drafts throughout the day. The server rechecks the child's local grade, scope and consent version around the call. Parent review, general consent for assignment and private answer keys govern publication to the child. [Provider eligibility](0002-provider-eligibility.md) · [Practice walkthrough](../IDENTITY_DEMO.md#try-parent-authored-practice-sets)

The generation prompt gives context and inference examples and instructs the model to separate any reading passage from the question. The server flags choice questions whose stem contains the correct choice or whose prompt labels an answer explicitly. It checks generated replies, edits and approvals. Previously saved drafts surface the warning when opened. [Provider eligibility](0002-provider-eligibility.md)
