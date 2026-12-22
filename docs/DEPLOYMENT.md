# Build and self-host AI Tutor

AI Tutor serves the website and API together. Use `http://localhost:8780` for local testing and an HTTPS reverse proxy for production. PostgreSQL and the material worker stay on the Compose network. Use separate installations for development fixtures and family records.

## Configure Firebase once

Use the same Firebase project for both files. Register the Web, Android and iOS apps once, with `bid.stephen.aitutor` as the native app ID. Enable Google and Email/Password in Firebase Authentication, and include `localhost` in **Authorized domains**.

| File | Setup |
|---|---|
| `app/assets/firebase.json` | Run the exporter below. It uses Firebase CLI to fetch and combine the public SDK settings for all three platforms. Copy the generated file to this same path on another build machine. |
| `backend/secrets/firebase-admin.json` | Copy the private service-account JSON to this path on the server. For a new key, download it from Firebase **Project settings → Service accounts**. The Firebase CLI SDK export produces client settings only. |

```sh
firebase login
python scripts/firebase_config.py --project aitutor-stephen
```

Both paths are gitignored. Flutter bundles only its public settings. Compose mounts the Admin file read-only in the API container. The API derives the project ID from that file. The service account needs Firebase Authentication read access for enrollment and revocation checks. Child sessions use PostgreSQL and the server identity key. [Firebase CLI](https://firebase.google.com/docs/cli) · [Firebase Admin setup](https://firebase.google.com/docs/admin/setup) · [Firebase Google sign-in](https://firebase.google.com/docs/auth/flutter/federated-auth#google)

### Enable exercise completion notifications

The Library reports queued and finished drafts regardless of push settings. To offer completion notifications, enable the Firebase Cloud Messaging API for the same project. Grant the server service account permission to send FCM messages and set `AITUTOR_EXERCISE_PUSH_ENABLED=true` in `backend/.env`. The worker uses the same read-only Admin credentials as the API.

- **Web** needs the public Web Push certificate key from **Firebase Project settings → Cloud Messaging → Web Push certificates**. Pass it to `python scripts/firebase_config.py --project aitutor-stephen --web-push-key <public-key>` or set the top-level `webPushKey` in the existing `app/assets/firebase.json`. Rebuild the web app. Test on localhost or HTTPS with browser notifications allowed. [Firebase Web Push setup](https://firebase.google.com/docs/cloud-messaging/web/get-started)
- **Android** uses the existing Firebase app and an installation with Google Play services. **iOS** needs the APNs authentication key uploaded in Firebase and a signing profile with Push Notifications enabled. [Firebase Flutter setup](https://firebase.google.com/docs/cloud-messaging/flutter/get-started)

In **Create exercises**, enable **Notify me when generation finishes** and allow the browser or app permission. Notifications are generic, expire within ten minutes and are sent once for each opted-in run. The Library shows the result even when push delivery is unavailable. [FCM lifespan](https://firebase.google.com/docs/cloud-messaging/customize-messages/setting-message-lifespan)

## Set up the server environment

Copy [backend/.env.example](../backend/.env.example) to `backend/.env`. For a new database, set `AITUTOR_DB_PASSWORD` and `AITUTOR_IDENTITY_KEY` to two independently generated values, for example with separate `openssl rand -hex 32` calls.

Restrict `backend/.env` and the Admin key to the deployment account. On a Linux host, grant the container's app UID read access to the Admin JSON with a file ACL or restricted ownership. From `backend/`, find the UID with `docker compose build api` followed by `docker run --rm --entrypoint id learning-companion-backend:local`. The current image uses UID `999`.

## Upgrading older English packs

Update the API, worker and client together. Revision 12 stores the original questions directly on older named sentence packs and their assignment snapshots. It skips deleted tasks, assignments linked to deleted tasks and removed assignments. Disabled tasks can be enabled again, so their questions still need to be preserved. Fresh installations and databases with no remaining named packs in use need no export. Run the normal upgrade for those installations.

If the migration rehearsal reports **Named English packs need their original questions**, keep the old release available. The migration stops before changing those records. Export the template definitions from the previous API image before replacing it. This command reads the bundled definitions only. Run it from the previous release’s `backend/` directory with the API running. Use a shell with UTF-8 output.

```sh
docker compose exec -T api python -c 'import json
from app.learning import english as e
packs = [*e.GROUPS, *("grammar." + key for key in e.BANK["grammar"])]
print(json.dumps({p: [e.draft(q) for q in e.template(p)] for p in packs}))' > ../sentence-packs.json
```

Use the trusted export from that installation. Test the upgrade against a disposable copy first. For a local Compose upgrade with the new checkout, keep the export outside the build context, back up the database and stop the old API and worker. From the new `backend/` directory, run the migration with the export mounted read-only.

```sh
docker compose build api
docker compose run --rm -v "$PWD/../sentence-packs.json:/tmp/packs.json:ro" migrate alembic -x sentence_packs=/tmp/packs.json upgrade head
```

Verify that the Library and assigned questions match the previous release, then resume normal startup. The running app does not use the export. For a managed deployment, use the same migration argument and mount for the rehearsal and authorised upgrade before resuming the standard deployment workflow.

## Build and run locally

On a fresh checkout, run `flutter pub get` and `dart run build_runner build` once from `app/` to create the gitignored Dart sources.

From the repository root after Docker Desktop starts, run the following.

```sh
cd app
flutter build web
cd ../backend
docker compose up -d
```

Open [AI Tutor](http://localhost:8780/). Compose initializes the database and serves the files from `app/build/web`. You can start the API before building the website. Run subsequent Compose commands from `backend/`. `docker compose stop` keeps PostgreSQL and materials in their named volumes.

For VS Code Chrome debugging, start the local backend, select **Chrome** as the Flutter device, and start a new debug session. Flutter 3.38 or later reads `app/web_dev_config.yaml` and forwards `/api/v1/` to port `8781`. If `AITUTOR_API_PORT` in `backend/.env` uses a different port, set the proxy target to that port and restart the debug session. Keep `localhost` in the Firebase authorized domains for Google sign-in. [Flutter development proxy](https://docs.flutter.dev/platform-integration/web/web-dev-config-file)

The worker processes queued exercise drafts through the configured AI provider. Use `docker compose ps` to check startup or add `--wait` to the startup command.

The default backend image build fetches the two pinned OCR models, verifies their SHA-256 checksums and caches them in the Docker image. The worker processes uploads locally. Set `AITUTOR_ENABLE_OCR=false` in `backend/.env` to build without printed OCR. Text-layer PDF extraction and manual transcription remain available. [RapidOCR model attribution](https://rapidai.github.io/RapidOCRDocs/latest/en/model_licenses/)

## Start with a fresh database

On a new host, the regular startup command applies the schema automatically. The first verified parent sign-in creates the administrator. Add children in Settings and create activities in Library. The database starts with five subjects, an empty question library and an empty skills catalogue.

Release 1 starts at Alembic revision `1`. Use a new Compose project for the first release if you want to retain a pre-release installation. Use the reset commands below to erase that project's data.

To erase a local installation, run these commands from `backend/` using the project name of that installation. The first command permanently removes its PostgreSQL records and stored material and audio files.

```sh
docker compose down --volumes
docker compose up -d --build --wait
```

To start an independent installation on the same machine, choose a different Compose project name in `backend/.env` and an unused `AITUTOR_API_PORT`. Use a separate database password and identity key. Database snapshots require the release that created them.

## Self-host with HTTPS

### Deploy to the existing VPS from Windows or macOS

Run [the Python deployment script](../scripts/deploy_vps.py) from the repository root. It uses Python 3’s standard library. Install Git, Flutter with Dart, OpenSSH (`ssh` and `scp`) and curl on the build machine. Set up key-based SSH access to `ubuntu@v1.stephen.bid` and verify the host key before the first deployment. The script deploys the current commit. Commit changes under `app/` and `backend/` first and make sure the local public Firebase configuration matches the server's Firebase project.

| Action | Windows | macOS |
| --- | --- | --- |
| Prepare and check on the VPS | `py -3 scripts/deploy_vps.py --prepare-only` | `python3 scripts/deploy_vps.py --prepare-only` |
| Deploy to production | `py -3 scripts/deploy_vps.py` | `python3 scripts/deploy_vps.py` |

If your Python 3 executable is named `python`, use it in place of `py -3` or `python3`. The existing PowerShell commands `.\scripts\deploy_vps.ps1` and `.\scripts\deploy_vps.ps1 -PrepareOnly` also launch the Python script.

Both modes build Flutter locally, upload the release, build the backend on the VPS and test pending migrations on an isolated database copy. The server uses its existing configuration and Firebase credentials. With `--prepare-only`, the live services stay up. A full deployment briefly stops the API and worker, saves a backup on the VPS, prints the backup path, and verifies the public site and web bundle.

For an offline check of the deployment client, run `python3 -m unittest scripts.test_deploy_vps` on macOS or `py -3 -m unittest scripts.test_deploy_vps` on Windows. These tests use a temporary Git repository and simulate the build, upload and public checks.

If startup fails at the original database revision, the script restarts the previous release. If a migration has already changed the revision, the script retains the database backup for a separate recovery decision.

### Manual deployment

Build the website as above, then put its `app/build/web` output at that same relative path on the server. Install `backend/.env` and `backend/secrets/firebase-admin.json` on the host, then start it with `docker compose up -d` from `backend/`. Use `http://127.0.0.1:8780/api/v1/health/ready` for a host-side health check. Keep the API port bound to loopback and back up the database and material volumes.

Add the production hostname to **Firebase Authentication → Settings → Authorized domains**. Point an Nginx HTTPS site at the loopback port. Use your actual domain and certificate paths and run `nginx -t` before reloading. The web app uses the address in the browser, so the same web build works on localhost and on the HTTPS site. [Nginx proxy module](https://nginx.org/en/docs/http/ngx_http_proxy_module.html)

```nginx
server {
    listen 443 ssl;
    server_name tutor.example.com;
    ssl_certificate /etc/letsencrypt/live/tutor.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/tutor.example.com/privkey.pem;
    client_max_body_size 25m;

    location / {
        proxy_pass http://127.0.0.1:8780;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    }
}
```

## Child devices and pairing

Deploy the API, worker and Flutter clients together with database revision 14. Old clients expect Firebase custom tokens for new pairings and workspace changes. Generate a new code after the upgrade. Keep the existing `IDENTITY_KEY` stable across deploys and restores.

A parent generates an eight-digit code for a child. Enter all eight digits on the second device, including leading zeros. The code works once within five minutes. A replacement cancels the previous unused code for that child and parent scope. Redemption allows six attempts per minute per peer and 120 across the service. A retry with the original request key can recover a lost response.

The server stores a keyed digest and a random nonce per session. The app uses [secure storage](https://pub.dev/packages/flutter_secure_storage) on Android and iOS. The web client needs a same-origin API, local storage for a marker and an HttpOnly cookie. Use HTTPS and forward the original scheme. Keep cookies and Authorization headers out of logs. Sessions last 365 days. Restoring with less than half the term left renews the session. Online sign-out ends the session. Revoke a lost device from the child's settings even if the device is offline.

### Existing Firebase device accounts

The updated app exchanges a valid legacy child sign-in automatically and preserves the device ID, child, access grants and learning records. The API clears the legacy UID after the saved session is used successfully. Parents continue to use Firebase. No Firebase account is deleted during upgrade.

Check remaining active legacy sign-ins on **each** installation sharing the Firebase project before any cleanup.

```sql
SELECT count(*) AS devices_awaiting_migration
FROM devices WHERE uid IS NOT NULL AND revoked_at IS NULL;
```

Keep accounts for devices still awaiting migration. After verification and separate approval, review only confirmed device UIDs against the database before removal. The original UID is `device-` followed by the device UUID without hyphens. Blank console fields alone are insufficient evidence for deletion.

## Parent accounts and family invitations

Approved Google and email sign-ins use [Firebase local persistence](https://firebase.google.com/docs/auth/web/auth-state-persistence). The app has no idle or fixed sign-in timer. The SDK refreshes short-lived tokens. Signing out, clearing site data or losing access can require signing in again. Refreshing a page keeps the requested route when the restored identity can access it.

A parent can set or change the six-digit PIN without signing in again. Changing it ends other PIN unlocks. After five incorrect guesses, wait five seconds between tries. **Switch to the child or sign out before handing over the device.** Parent access stays open across web tabs and browser restarts in the same profile. The browser keeps a random marker in local storage and an HttpOnly cookie for up to a year. It never saves the PIN. The API rechecks the device, family access and PIN version. Blocking cookies or local storage can require entering the PIN after a reload. Native PIN unlocks last for the running app session.

Update the API, worker and client together. Revision 13 clears old temporary unlocks once and keeps existing PINs. An audited focus override still requires authentication within five minutes. An override challenge leaves the rest of the parent workspace open.

The first adult to complete verified Firebase sign-in on an empty app database becomes administrator. For email and password registration, verify the address and then sign in. For Google, sign in with the intended adult account. Claim the first account over localhost or a private connection before exposing the site. Existing installations keep their current administrator.

- **Request another verification email.** Sign in with Google or email and password. When the address needs verification, the app displays it with **Resend verification email**. Tap once without entering credentials again. The same action is available after registration. Check the inbox and spam folder, open the link, then return to sign in. Invited parents should return to the invitation link. Changing the email, starting another sign-in or switching roles clears the previous resend option. If Firebase limits requests, wait before retrying. An accepted request does not confirm inbox delivery.
- **Use Google and a password on one account.** Sign in directly with Google and choose **Settings → Add password**. Confirm the password for the email shown. Both methods use the same [Firebase account](https://firebase.google.com/docs/auth/flutter/account-linking). If Firebase requests verification again after linking, choose **Resend verification email**. A shared device unlocked with a parent PIN cannot add a password.
- **Invite a parent to your family.** In **Settings → Family invitations & access**, select **Invite parent**, enter their email and choose the children to share. Send the one-time link privately. The recipient opens the link and signs in with the verified address within seven days. They can register from that page. No separate administrator approval is needed.
- **Review new accounts.** New email registrations appear in **Settings → Account approvals (admin)** once verified. Open or refresh the list to check verification. Google sign-in submits the request directly. The administrator can choose **Invite to my family** or **Approve separate family**. A separate family is created on the next ordinary sign-in. An invited parent can still join if their automatically created family is unused. Families with records stay separate.

Update the API and app together. The registration endpoint uses the Firebase token to record the request. The API checks verification for those accounts with Firebase Admin when listing and approving requests. For older registrations that never reached the API, use an invitation link or sign in once to request independent access.

An operator can also approve a verified adult directly from `backend/`. If no administrator exists, that account becomes the administrator.

```sh
docker compose exec -T api python -m app.identity.provision --email 'parent@example.com'
```

## Backup, restore and monitoring

Run `docker compose exec -T worker python -m app.operations` from `backend/` for aggregate job delay, pending deletion and free-disk checks. A nonzero exit status reports an alert. Monitor HTTPS readiness, PostgreSQL storage and backup age from the host.

Use GnuPG with a verified recipient public key. Keep the decryption key separately. Schedule an encrypted database and material snapshot nightly and copy the finished directory off-host. The script briefly stops the API and worker for a consistent snapshot and restarts them afterward. A finished snapshot has a `manifest.json` with archive checksums. Finish pending file deletions before taking a snapshot. [GnuPG documentation](https://gnupg.org/documentation/manuals/gnupg/Operational-GPG-Commands.html)

```sh
python ops/backup.py /path/to/protected/backups --project aitutor-local --recipient BACKUP_PUBLIC_KEY_FINGERPRINT
python ops/backup.py /path/to/protected/backups --project aitutor-local --recipient BACKUP_PUBLIC_KEY_FINGERPRINT --journal-only
```

Keep the latest encrypted deletion journal separately from older database snapshots. Update that copy after completed deletions and retain it for the life of the snapshots it covers. Review the proposed 30-day backup window, 24-hour recovery point and four-hour recovery time on the selected host. Configure alerts for missed backups, failed journal copies and delayed cleanup. Keep the Firebase server credential and server environment in the host’s protected secret store.

Restore into a new isolated Compose project with the API and worker stopped. Verify both manifests against the encrypted files. These pipelines use a POSIX shell and a privileged operator account for the isolated database.

```bash
set -o pipefail
docker compose -p aitutor-restore up -d --wait postgres
gpg --decrypt "$SNAPSHOT/database.dump.gpg" |
  docker compose -p aitutor-restore exec -T postgres pg_restore --single-transaction --no-owner --no-privileges -U learning_companion -d learning_companion
gpg --decrypt "$SNAPSHOT/materials.tar.gpg" |
  docker compose -p aitutor-restore run --rm --no-deps -T worker tar -xf - -C /var/lib/aitutor/materials
gpg --decrypt "$JOURNAL/deletions.tar.gpg" |
  docker compose -p aitutor-restore run --rm --no-deps -T worker sh -ec '
    mkdir -p /tmp/latest-journal
    tar -xf - -C /tmp/latest-journal
    exec python -m app.privacy.restore /tmp/latest-journal/.child-deletions
  '
```

Use the backend image for the snapshot's schema revision. Verify representative records and files and confirm deleted children are absent. Start the isolated API and worker on a separate local API port and record the snapshot age and time to readiness.

Set `AITUTOR_PRIVACY_MAINTENANCE=true` in `backend/.env` after reviewing the expiry policy for that installation. The worker uses each child’s temporary capture and tutor history limits. Approved library items and learning evidence follow the child’s deletion lifecycle.

## Build Android and iOS

Set the native API origin with the Firebase exporter's `--api-origin` option or edit `apiOrigin` in `app/assets/firebase.json` before building. Use HTTPS for an internet-facing server. Native builds default to `http://localhost:8780`. For local Android testing, connect the device or emulator with ADB and run `adb reverse tcp:8780 tcp:8780`. The iOS simulator can use localhost when the server runs on the same Mac.

All Android and iOS builds accept a private IPv4 address over HTTP on a trusted local network. Set the native API origin to the server's LAN address, such as `http://192.168.1.10:8781`, and allow Local Network access when iOS prompts. Create a local `backend/compose.override.yaml` with the same LAN address and API port. The example below uses `AITUTOR_API_PORT=8781` in `backend/.env`.

```yaml
services:
  api:
    ports:
      - '192.168.1.10:8781:8000'
```

Run `docker compose up -d --no-deps --no-build --wait api` from `backend/` to apply the port binding to an existing local server. The base Compose file also publishes the loopback address. Connect the phone to the same network and check `/api/v1/health/ready` on the LAN origin.

- **Android** · Add the relevant signing certificate SHA-1 to Firebase, including the Play app-signing certificate if applicable. Re-run the exporter afterward. Store the release keystore settings in the ignored `app/android/key.properties`. From `app/`, run `flutter build appbundle` or `flutter build apk`. Use `flutter build apk --debug` for a debug-signed APK. [Flutter Android release](https://docs.flutter.dev/deployment/android)
- **iOS** · Use macOS with Xcode and signing for `bid.stephen.aitutor`. The build reads the Google return URL scheme from the same public Firebase file. From `app/`, run `flutter build ipa`. [Flutter iOS release](https://docs.flutter.dev/deployment/ios) · [Google sign-in for iOS](https://pub.dev/packages/google_sign_in_ios)

## AI providers and Azure Speech

The backend calls OpenAI Chat Completions through the OpenAI Python SDK and calls native Gemini GenerateContent over HTTPS. Set one provider in `backend/.env`. The base URL, model and `AI_API_KEY` must come from the same Sub2API group. [OpenAI Chat Completions](https://developers.openai.com/api/reference/resources/chat/subresources/completions/methods/create) · [Gemini GenerateContent](https://ai.google.dev/api/generate-content) · [Sub2API routes](https://github.com/Wei-Shaw/sub2api/blob/main/backend/internal/server/routes/gateway.go)

| `AI_PROVIDER` | `AI_BASE_URL` | `AI_MODEL` |
| --- | --- | --- |
| `openai` | `https://api.stephen.bid/v1` | `gpt-6-luna` |
| `gemini` | `https://api.stephen.bid/antigravity/v1beta` | `gemini-3.8-flash` |

Use the base path exposed by your group. Enter the model ID exactly as the gateway expects it. For native Gemini, use the ID after `models/`. For an existing installation, update its `.env` to the `AI_*` settings before rebuilding. Run `docker compose up -d --build --wait` from `backend/` to apply the update.

Run a single approved synthetic evaluation from `backend/` to check the teaching response and follow-up exercise.

```sh
uv run --locked --env-file .env python -m app.tutor.evaluate --case addition --send-synthetic
```

### Enable parent practice drafting

After configuring an AI provider, open **Library → Create exercises** and enter a teaching brief. The worker generates the draft in the background. Review and save the questions, then choose **Assign** from the saved activity.

Set `AZURE_TTS_REGION` and `AZURE_TTS_KEY` in `backend/.env`, then restart Compose. Save a word list from **Library → Create exercises → Dictation**. The worker submits saved vocabulary to the matching regional Azure Speech endpoint and caches the clips by task version. Child voice tutoring uses device speech where available and offers typed input. [Azure Speech TTS](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-text-to-speech)

Word review on Android, iOS and web uses Azure Speech and requires the API update and database revision 9. The API uses the same Azure Speech settings. A review request sends the sentence index, word boundaries and voice to the server. The server checks the child’s assignment and exam status, reuses matching audio or sends only the selected vocabulary to Azure, and caches the clip by task version and voice. New clips can incur Azure charges. The per-voice character budget for distinct clips is twice the length of the assigned list. A failed clip can be tried once more after one minute. If a clip is unavailable, the app hides the audio button and shows a written clue. Word review never switches to a device voice.

[English passages](ENGLISH_M2.md) use the existing task and English event storage at revision 14. Update the app, API and worker together. Saving a passage can queue UK and US English audio for the reviewed chunks, selected vocabulary and reconstructed sentences. Remove personal information before previewing or saving. Playing an unsaved reading can send that reading to Azure Speech and incur charges. The editor keeps the most recent preview in memory. Changing the text, voice or punctuation treatment can require another request. Saved clips are reused when available. Plain text can be entered locally. The existing attachment provider handles optional transcription, including [numbered answer sheets](ENGLISH_M2.md#scanning-a-completed-passage). Crop out personal details before confirming each upload.

New English dictation lists default to adaptive practice. When a reviewed list with this option enabled is saved, the existing exercise worker can send up to 50 filtered words to the configured provider. The request excludes learner answers. Pending lists can run when a provider is configured later. Verify guardian authorization and provider eligibility before enabling the provider. Without it, typed practice uses the original list for retries.

When Azure Speech fails, choose **Retry all audio** in the exercise editor to queue all failed recordings for that version. Ready recordings are kept. To add spoken punctuation to an existing dictation list, open it in the Library and save it. Assign the new version when its audio is ready.

### Parent reference attachments

The selected gateway and model must accept inline images and PDFs for exercise generation and dictation scanning. Upload reference material without personal details. On Android and iOS, select photos from the library or use the camera. The app compresses photos to JPEG before applying the upload budget. For dictation photos, drag the four corners around the text and confirm the crop. The app sends the cropped image. PDFs are sent as selected, and plain-text references are sent as text. Dictation detects the language from the combined scanned and typed entries and requires a single language per list.

### Written-answer assessment

Written answers eligible for an AI suggestion use the configured provider. The operator verifies the provider's eligibility and guardian authorization before enabling the route for children's work. In exams, suggestions are generated after the submit response and become visible on reload or in parent Progress once the result is available.

### AI message logs

Set `AI_LOG_MESSAGES=true` in `backend/.env` and run `docker compose up -d` from `backend/`. Then run `docker compose logs -f api worker` and look for `ai_messages`. These entries contain prompt and reply text in local Docker logs, including any personal details typed into messages. Use `AI_LOG_MESSAGES=false` and recreate the services to stop recording new messages. Existing entries follow Docker's log retention.

### Child Tutor AI

Tutor uses the configured AI provider and uses local guidance when the settings are absent or the model response cannot be used. Deploy a build with these settings to a child-facing installation only after verifying the configured provider's eligibility for the homework text it will receive.

Tutor sends questions and follow-ups as entered, including links and email addresses if someone includes them. Use synthetic questions for development. The provider can signal that a request is off topic, and the server returns a fixed redirect. Photos, PDFs and private answer keys stay local.
