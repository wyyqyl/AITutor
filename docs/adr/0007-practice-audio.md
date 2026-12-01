# ADR 0007 · Local playback for basic practice

**Status** · Accepted for synthetic development | **Date** · 2026-11-25

## Decision

Ship short, versioned WAV clips for the synthetic practice bank. Render them offline during authoring and keep them with the backend catalogue. The child fetches the requested voice through a scoped exercise after pairing. The response includes the audio bytes with `Cache-Control: no-store`. Publish voice choices with the question while keeping dictation text, accepted variants and the post-attempt answer on the server.

Start Chinese dictation in Mandarin and remember a different voice while that activity is open. Start and repeat playback on request. Children choose when to listen and when to submit their answer. A child may skip an audio item from the practice header. The skip records an unassessed event and earns zero evidence credit. A paper dictation entry records work for review and carries zero independent evidence credit. Every typed, paper or skipped response keeps its mode in the attempt record.

## Reproduction and scope

The seven clips in `backend/app/learning/audio/` use original synthetic text. They were rendered with Debian Bookworm eSpeak NG `1.51+dfsg-10+deb12u2` in a container with networking disabled. Explicit Pinyin uses the `cmn-latn-pinyin` voice, Traditional Chinese uses `yue`, and English uses `en-us`. Only the resulting PCM clips ship. [eSpeak NG languages](https://github.com/espeak-ng/espeak-ng/blob/master/docs/languages.md)

Run `python spikes/build_practice_audio.py` from the repository root with eSpeak NG on `PATH` and `PYTHONPATH` set to `backend`. The script writes mono WAVs, checks their duration and prints phonemes for review. Publish changed audio under a new content version so old records retain their meaning.

This milestone verifies browser playback with synthetic data. Native mobile playback and classroom pronunciation review belong to device and quality gates. Voice recording, speech recognition and external TTS remain gated.
