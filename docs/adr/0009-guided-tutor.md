# ADR 0009 · Guided tutor and independent checks

**Status** · Implemented for local Phase 2 verification | **Date** · 2026-11-25

## Decision

Bind a lesson to one authorized focus session, child, subject and objective. Homework help starts with the understand objective and one typed question or the exact capture revision confirmed by the child. Admit the question through the existing focus policy. Start with guidance, followed by an optional independent question. Guided practice and Explore select from a private verified bank with explicit sample enrollment. Parents enable Explore by subject through Study limits. A school capture needs separate parent approval to become reusable. [Materials and source approval](0004-self-hosted-deployment.md) · [Focus policy and time](0008-focus-policy-and-time.md)

Python chooses the transition and available controls. Offer hints, a separately verified worked example and a fresh independent question. The independent check accepts an answer without assistance, uses the same deterministic grading transaction as normal practice and creates an ordinary learning record. A simple recognized addition expression can receive deterministic feedback in the original homework session. Open-ended homework and submitted methods remain unassessed and available for review. Repeated answers to the original exercise do not create a second learning record. Record which exercise was the independent transfer for mastery and correction replay. The exam policy exposes answer submission only. Exam authoring and delivery belong to the exam milestone.

The Pydantic AI adapter accepts an explicitly injected model and capability. Its read-only tool receives the authorized teaching action, topic, language, grade band, limited effective skill outcomes and up to two short approved excerpts. The application sets the scope and treats excerpts as quoted data. The response allows a prescribed action, limited presentation style and bounded citation indices. The running app has an empty external capability registry and uses reviewed teaching copy and the verified bank. Automated tests inject FunctionModel for action validation and recovery. [Pydantic AI testing](https://pydantic.dev/docs/ai/guides/testing/) · [Usage limits](https://pydantic.dev/docs/ai/api/pydantic-ai/usage/) · [Provider eligibility](0002-provider-eligibility.md)

## Durability and privacy

The child lock serializes lesson state changes, attempts and turn reservation. A browser retry uses the same idempotency key. Model work runs outside the transaction. Recheck ownership, access and focus authorization before releasing the result. Logs and usage records exclude question and reply text.

The web app restores the paired Firebase device session in the current tab. Reopening Tutor in that tab can resume the authorized lesson after refresh or API restart. Child and parent reads use their existing scoped identity checks. Real child records and external models require the documented privacy and provider approvals. [Local verification](../IDENTITY_DEMO.md#verify-the-adaptive-tutor)

## Child Tutor workspace redesign

The chat workspace projects each saved homework lesson and its turns into one conversation. History uses a cursor made from the last activity timestamp and lesson ID. Titles come from verified topics or subject labels. Transcript and linked file reads require the active child identity and matching access version. Prior solutions respect the current solution setting. Drafts are held in app memory, scoped to the child and conversation, and cleared on an identity change.

PNG, JPEG and PDF use the existing private, validated homework capture pipeline. The child can select multiple files, then choose and confirm one question on one page for the chat's learning objective. Only that source appears in the saved chat. Photos and PDFs stay in the local materials pipeline. Tutor derives the subject from the draft and manages pause on inactivity and chat changes. Paused lessons can resume while their focus admission remains valid. Expired lessons remain readable and a new question starts a new session. No schema migration is required.

## Follow-up questions and synthetic model evaluation

The fresh baseline has no Tutor catalogue. For recognized addition and fraction questions, Tutor generates a new calculation and checks it deterministically. For other questions with a configured model, Tutor requests one fresh choice question. The server validates its shape and keeps the child's answer pending parent review. Both flows store the question under the child's scope.

An isolated operator evaluator sends one fixed synthetic addition case to the configured LiteLLM route. The model writes short guidance and proposes operands. Local validation enforces the reply shape and checks that the proposed addition is new and carries a ten. The evaluator runs separately from the child app. Enable live tutoring only after exact upstream and child-privacy review, consent controls and teaching-quality evidence. [Provider ADR](0002-provider-eligibility.md) · [Synthetic evaluation](../DEPLOYMENT.md#litellm-and-azure-speech)

## Text homework guidance · Milestone 3.8

The homework view keeps the original typed or confirmed text, gives a first step and offers a separate worked example. Children can submit an original attempt or proceed to a fresh verified question. The server keeps the follow-up key private and records only the fresh check as independent learning evidence. A versioned parent policy can allow verified arithmetic solutions after a saved original attempt. Direct commands and resumed views use the current permission.

## Child Tutor AI

Tutor resolves its model from the existing LiteLLM configuration. The operator verifies provider eligibility for child traffic before deploying with live credentials. The service binds a pending turn to the configured endpoint, model, credential and child. It checks identity, access version, activity and focus admission before dispatch and release. Existing approval records belong to the separate written-assessment workflow.

Tutor sends eligible first questions and follow-ups as entered and asks the provider for age-appropriate guidance. The provider can signal an off-topic request, and the server returns a fixed redirect. Explicit prompt injection remains local. Tutor access and history are available during a timed paper. The paper keeps its deadline and private answers. The renderer treats Markdown as text with limited formatting. Failed calls log a category and optional HTTP status and use local guidance. [Setup](../DEPLOYMENT.md#child-tutor-ai)
