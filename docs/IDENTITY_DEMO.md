# Verify account access and learning workflows

Use the regular application and Firebase. Use a separate local installation and fictional names for development verification. [Local setup](DEPLOYMENT.md#build-and-run-locally)

## Parent enrollment and devices

1. Open [AI Tutor](http://localhost:8780/) and select the **Parent** tab. Continue with Google or sign in after verifying your email. On an empty app database, this first verified sign-in creates the administrator.
2. For later registrations, sign in as the administrator and open **Settings → Parent registrations**. Approve the requested address. Each approved account gets a separate household.
3. In **Settings**, select **Add child**. Enter a name, grade and avatar. The child appears directly in Settings. Open the child's row to access profile, device and privacy settings.
4. Use **Switch to child** on the parent device. Set a six-digit parent PIN in Settings to switch back with that PIN. For a separate device, use **Pair device** in the child's parent settings. Enter the code in the **Child** tab on the other device.
5. Create two enabled profiles. Tap the avatar and name on the child's **Today** page and choose another enabled profile. Returning to the parent workspace requires parent authentication.
6. Switch back and forth in the same browser. Check that it reuses the child's shared device. Use **Revoke** for known obsolete devices.
7. **Disable** suspends access and pairing. **Enable** restores access to existing paired devices. **Delete child** removes the profile and runs the scheduled deletion workflow. Export the record first if you need a copy.

## Invite a parent

1. Sign into AI Tutor as the family owner and open **Settings → Parents & access → Invite parent**.
2. Enter the other parent's email and select the children they can manage. Select **Create link → Copy link** and send it to them yourself. The link expires in seven days and works once. Create the link on a host that both people can reach.
3. The invited parent opens the link in their browser. They can use Google or email and password with the invited address. For a new email and password account, verify the email and return to the invitation to sign in. They can accept while a registration request is waiting for administrator approval. An email account already approved for its own family keeps that family.
4. From a second browser session, verify the invited parent can assign a Library activity and open Progress for the selected child. In the owner's session, use **Edit child access** to change the selection or **Remove access** to disconnect that parent. Test that a saved link to the removed child's page is denied and that the owner still sees the child's work.

## Try parent-authored practice sets

In **Library → Activities**, choose **Create exercises**, select a mode and enter a fictional learning brief or dictation words. Review and save the draft. Choose **Assign** from the activity, select a child and optionally set a due date. Open the assignment on the child’s **Today → Tasks** tab.

In a practice or timed-paper draft, check each question's **Primary skill** and **Secondary skill**. Change the labels in the question editor and save. Future drafts can reuse the household's saved labels. Once the child answers eligible practice questions, open **Progress → Accuracy** and tap a row under **Accuracy by skill** to see those answers.

Open **Library → Assignments** to view completion and edit the due date or child. Tap the activity title to open it, or use the unassign icon to withdraw the assignment. In **Progress**, tap **Answers** and the activity to see saved answers. Open an answer to review or correct its assessment. [LiteLLM configuration](DEPLOYMENT.md#enable-parent-practice-drafting)

## Verify the adaptive tutor

In the child workspace, open **Tutor** and send a question or a follow-up. Use the attachment control to add a photo or PDF and confirm the question extracted from it. On supported devices, speech input puts a transcript in the composer for editing before Send. When Tutor offers a similar question, answer it by yourself to record independent practice. [LiteLLM configuration](DEPLOYMENT.md#child-tutor-ai)

## Verify access boundaries

- Assign a task to one child and confirm siblings' Today pages omit it. Disable it and confirm it disappears from the assigned child's Today. Saved answers remain visible to the parent in Overview.
- In dictation **Learn** and **Practice**, use the previous and next icons. In Practice, reveal a word, move forward, then return and confirm that the answer is hidden again. In **Exam**, verify automatic movement after the writing interval and hidden answers.
- Open the child's parent settings and adjust **Tutor controls**. Start Tutor as the child and check that the current policy controls the session. Restore the previous setting after checking.

## Targeted checks

Set `DB_*` and `IDENTITY_TEST_DATABASE=1` for a disposable PostgreSQL database named `aitutor_identity_test`. Run from `backend/`.

```sh
uv run --locked alembic upgrade head
uv run --locked pytest -q tests/test_family_access.py tests/test_family_tasks.py tests/test_identity.py tests/test_workspace_access.py
```

The tests inject test identities, clocks and provider responses inside the test process.
