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

Both paths are gitignored. Flutter bundles only its public settings. Compose mounts the Admin file read-only in the API container. The API derives the project ID from that file. The service account needs Firebase Authentication read access for enrollment and revocation checks. The Admin private key signs device tokens. [Firebase CLI](https://firebase.google.com/docs/cli) · [Firebase Admin setup](https://firebase.google.com/docs/admin/setup) · [Firebase Google sign-in](https://firebase.google.com/docs/auth/flutter/federated-auth#google)

### Enable exercise completion notifications

The Library reports queued and finished drafts regardless of push settings. To offer completion notifications, enable the Firebase Cloud Messaging API for the same project. Grant the server service account permission to send FCM messages and set `AITUTOR_EXERCISE_PUSH_ENABLED=true` in `backend/.env`. The worker uses the same read-only Admin credentials as the API.

- **Web** needs the public Web Push certificate key from **Firebase Project settings → Cloud Messaging → Web Push certificates**. Pass it to `python scripts/firebase_config.py --project aitutor-stephen --web-push-key <public-key>` or set the top-level `webPushKey` in the existing `app/assets/firebase.json`. Rebuild the web app. Test on localhost or HTTPS with browser notifications allowed. [Firebase Web Push setup](https://firebase.google.com/docs/cloud-messaging/web/get-started)
- **Android** uses the existing Firebase app and an installation with Google Play services. **iOS** needs the APNs authentication key uploaded in Firebase and a signing profile with Push Notifications enabled. [Firebase Flutter setup](https://firebase.google.com/docs/cloud-messaging/flutter/get-started)

In **Create exercises**, enable **Notify me when generation finishes** and allow the browser or app permission. Notifications are generic, expire within ten minutes and are sent once for each opted-in run. The Library shows the result even when push delivery is unavailable. [FCM lifespan](https://firebase.google.com/docs/cloud-messaging/customize-messages/setting-message-lifespan)

## Set up the server environment

Copy [backend/.env.example](../backend/.env.example) to `backend/.env`. For a new database, set `AITUTOR_DB_PASSWORD` and `AITUTOR_IDENTITY_KEY` to two independently generated values, for example with separate `openssl rand -hex 32` calls.

Restrict `backend/.env` and the Admin key to the deployment account. On a Linux host, grant the container's app UID read access to the Admin JSON with a file ACL or restricted ownership. From `backend/`, find the UID with `docker compose build api` followed by `docker run --rm --entrypoint id learning-companion-backend:local`. The current image uses UID `999`.

## Build and run locally

On a fresh checkout, run `flutter pub get` and `dart run build_runner build` once from `app/` to create the gitignored Dart sources.

From the repository root after Docker Desktop starts, run the following.

```sh
cd app
flutter build web
cd ../backend
docker compose up -d
```

Open [AI Tutor](http://localhost:8780/). Compose initializes the database and serves the files from `app/build/web`. You can start the API before building the website. Run subsequent Compose commands from `backend/`. `docker compose stop` keeps PostgreSQL and materials in their named volumes. [Account and task walkthrough](IDENTITY_DEMO.md)

For VS Code Chrome debugging, start the local backend, select **Chrome** as the Flutter device, and start a new debug session. Flutter 3.38 or later reads `app/web_dev_config.yaml` and forwards `/api/v1/` to port `8781`. If `AITUTOR_API_PORT` in `backend/.env` uses a different port, set the proxy target to that port and restart the debug session. Keep `localhost` in the Firebase authorized domains for Google sign-in. [Flutter development proxy](https://docs.flutter.dev/platform-integration/web/web-dev-config-file)

When AI drafting is configured, the API and worker load LiteLLM. Keep the worker running to process queued exercise drafts. Use `docker compose ps` to check startup or add `--wait` to the startup command.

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

The first adult to complete verified Firebase sign-in on an empty app database becomes administrator. For email and password registration, verify the address and then sign in. For Google, sign in with the intended adult account. Claim the first account over localhost or a private connection before exposing the site. Later adults request access when they sign in. The administrator approves them in **Settings → Parent registrations**. Approved adults get separate households. Existing installations keep their current administrator.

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

Use the backend image for the snapshot's schema revision. The replay clears homework provider authorizations that may have been withdrawn since the snapshot. Verify representative records and files and confirm deleted children are absent. Start the isolated API and worker on a separate local API port and record the snapshot age and time to readiness. Re-register the required authorization before resuming external child homework help.

Set `AITUTOR_PRIVACY_MAINTENANCE=true` in `backend/.env` after reviewing the expiry policy for that installation. The worker uses each child’s temporary capture and tutor history limits. Approved library items and learning evidence follow the child’s deletion lifecycle.

## Build Android and iOS

For a production native app, run the Firebase exporter with `--api-origin https://tutor.example.com`, or set `apiOrigin` in the public JSON before building. Native builds default to `http://localhost:8780`. For local Android testing, connect the device or emulator with ADB and run `adb reverse tcp:8780 tcp:8780`. The iOS simulator can use localhost when the server runs on the same Mac. A physical iPhone should use an HTTPS host address it can reach.

- **Android** · Add the relevant signing certificate SHA-1 to Firebase, including the Play app-signing certificate if applicable. Re-run the exporter afterward. Store the release keystore settings in the ignored `app/android/key.properties`. From `app/`, run `flutter build appbundle` or `flutter build apk`. Use `flutter build apk --debug` for a debug-signed APK. [Flutter Android release](https://docs.flutter.dev/deployment/android)
- **iOS** · Use macOS with Xcode and signing for `bid.stephen.aitutor`. The build reads the Google return URL scheme from the same public Firebase file. From `app/`, run `flutter build ipa`. [Flutter iOS release](https://docs.flutter.dev/deployment/ios) · [Google sign-in for iOS](https://pub.dev/packages/google_sign_in_ios)

## LiteLLM and Azure Speech

The backend uses the LiteLLM Python SDK for Tutor, parent exercise drafting and the synthetic evaluator. Set one route in `backend/.env` and use its gateway key for `LITELLM_API_KEY`. Choose the protocol exposed by your Sub2API group. [LiteLLM SDK](https://docs.litellm.ai/docs/) · [Sub2API routes](https://github.com/Wei-Shaw/sub2api/blob/main/backend/internal/server/routes/gateway.go) · [Provider eligibility](adr/0002-provider-eligibility.md)

| Sub2API route | `LITELLM_BASE_URL` | `LITELLM_MODEL` |
| --- | --- | --- |
| OpenAI-compatible | `https://api.stephen.bid/v1` | `openai/gpt-6-luna` |
| Native Gemini | `https://api.stephen.bid/v1beta` | `gemini/<model-id-from-your-group>` |

Use the Gemini base path configured for your group, which can differ from the example. An OpenAI-compatible group can expose a Gemini alias too. Use `openai/<alias>` with that group's base. An existing bare OpenAI-compatible model ID such as `gpt-6-luna` still works. Apply configuration changes with `docker compose up -d` from `backend/`. [LiteLLM OpenAI-compatible routes](https://docs.litellm.ai/docs/providers/openai_compatible) · [LiteLLM Gemini](https://docs.litellm.ai/docs/providers/gemini)

Run a single approved synthetic evaluation from `backend/` to check the teaching response and follow-up exercise.

```sh
uv run --locked --env-file .env python -m app.tutor.evaluate --case addition --send-synthetic
```

### Enable parent practice drafting

Set `LITELLM_BASE_URL`, `LITELLM_MODEL` and `LITELLM_API_KEY` as shown above and run `docker compose up -d` from `backend/`. Open **Library → Create exercises** and enter a teaching brief. The worker generates the draft in the background. Review and save the questions, then choose **Assign** from the saved activity. [Practice walkthrough](IDENTITY_DEMO.md#try-parent-authored-practice-sets)

Set `AZURE_TTS_REGION` and `AZURE_TTS_KEY` in `backend/.env`, then restart Compose. Save a word list from **Library → Create exercises → Dictation**. The worker submits saved vocabulary to the matching regional Azure Speech endpoint and caches the clips by task version. Child voice tutoring uses device speech where available and offers typed input. [Azure Speech TTS](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-text-to-speech)

### Parent reference attachments

Parent exercise generation and dictation word recognition use the LiteLLM route above. The gateway and model must accept inline images and PDFs. Upload reference material without personal details. The app sends original images and PDFs and the contents of plain-text references. Dictation combines the returned words with typed words on the server. [Provider eligibility](adr/0002-provider-eligibility.md)

### Reviewed written-answer assessment

A route review is the approval record for sending child data through a specific gateway, model and use. Written-answer assessment checks this record and the child's guardian authorization before sending an answer. Use the Compose project that owns the database. After verifying eligibility for the exact account, regions, child age band and written-response data class, record the evidence, a UTC expiration date and the guardian's authorization for each child UUID. [Provider eligibility](adr/0002-provider-eligibility.md)

```sh
docker compose exec api python -m app.tutor.homework --scope exercise-assessment-text review --reference ASSESSMENT_REVIEW --expires YYYY-MM-DD
docker compose exec api python -m app.tutor.homework --scope exercise-assessment-text grant CHILD_UUID --reference GUARDIAN_CONSENT_RECORD
```

Use `revoke CHILD_UUID` or `disable` with the relevant `--scope` to withdraw access. Changing the gateway endpoint, model or key requires a new review. For exam questions, recommendations are generated after the submit response and become visible on reload or in parent Progress once the result is available.

### Child Tutor AI

Tutor uses `LITELLM_BASE_URL`, `LITELLM_MODEL` and `LITELLM_API_KEY` from `backend/.env`. It uses local guidance when those settings are absent or when the model response cannot be used. Deploy a build with these settings to a child-facing installation only after verifying the configured provider's eligibility for the homework text it will receive. [Provider eligibility](adr/0002-provider-eligibility.md)

Tutor sends questions and follow-ups as entered, including links and email addresses if someone includes them. Use synthetic questions for development. The provider can signal that a request is off topic, and the server returns a fixed redirect. Photos, PDFs and private answer keys stay local. [Homework decision](adr/0009-guided-tutor.md#child-tutor-ai)
