# ADR 0004 · Self-hosted deployment and document processing

**Status** · Local development and future self-hosting confirmed | **Date** · 2026-11-24

## Decision

Develop locally on Docker Desktop. The owner will select and operate the deployment host. Retain Docker Compose, a shared backend image for API and one worker, private PostgreSQL and private files. Use Nginx TLS ingress to a loopback API as applicable to the selected host. Keep jobs bounded, with PostgreSQL leases and stable dedupe keys. Pin images after validating the target platform and runtime. Back up the database and files off-host with encryption and a tested restore path. [System design §11](../SYSTEM_DESIGN.md#11-worker-reliability-deployment-and-observability) · [Docker multi-platform builds](https://docs.docker.com/build/building/multi-platform/) · [PostgreSQL image](https://hub.docker.com/_/postgres)

## OCR and PDF candidates

Use BSD-3-Clause `pypdf` for text-layer extraction. Page rendering needs a separate reviewed renderer. PyMuPDF is AGPLv3 or commercial and needs an explicit license decision if proposed. `rapidocr==3.10.0`, `onnxruntime==1.32.0` and `pypdf==7.1.1` resolved for CPython 3.12.9, `aarch64-manylinux_2_28`, including the headless OpenCV wheel. RapidOCR is Apache-2.0 and ONNX Runtime is MIT. Verify licenses and hashes for the **exact** model, dictionary, fonts and native dependencies used. The upstream model notice describes its registered models and treats dictionary and font assets separately. [pypdf extraction and limitations](https://pypdf.readthedocs.io/en/stable/user/extract-text.html) · [pypdf license](https://pypi.org/project/pypdf/7.1.1/) · [PyMuPDF licensing](https://pymupdf.io/licensing) · [RapidOCR release](https://pypi.org/project/rapidocr/3.10.0/) · [Model notices](https://github.com/RapidAI/RapidOCR/blob/main/python/MODEL_LICENSES.md) · [ONNX Runtime wheels](https://pypi.org/project/onnxruntime/1.32.0/#files)

## Local OCR smoke

Use a disposable image based on `python:3.12-slim-bookworm@sha256:82836454a795d9d75549a9e157fd08dbac6c383292cf89e99f4248a97ce6b2ff`. Install from binary wheels with `python -m pip install --only-binary=:all: rapidocr==3.10.0 onnxruntime==1.32.0 pypdf==7.1.1 Pillow==13.0.0`. Provision the two Apache-2.0 models below from the versioned upstream registry and verify their SHA-256 values. Use the workstation's installed Microsoft JhengHei font as `font.ttc` for synthetic rendering. The project distributes neither the font nor the models. [RapidOCR v3.10.0 registry](https://github.com/RapidAI/RapidOCR/blob/v3.10.0/python/rapidocr/default_models.yaml) · [Model licenses](https://github.com/RapidAI/RapidOCR/blob/v3.10.0/python/MODEL_LICENSES.md)

| Model file | SHA-256 |
|---|---|
| `PP-OCRv6_det_small.onnx` | `090f04abcd9d9a7498bc4ebf677e4cb9bdce1fe4197ddb7e529f1ef44e1ff94f` |
| `PP-OCRv6_rec_small.onnx` | `6f327246b50388f3c176ae304bd95767ea6dc0c9ae92153ef8cbe210b3c14884` |

Bind the asset directory and [smoke script](../../spikes/ocr_smoke.py) read-only at `/assets` and `/opt/ocr_smoke.py`. Run `python -B /opt/ocr_smoke.py /assets` in the disposable image with `--network none --memory 768m --cpus 1 --pids-limit 64`. The four-line fixture matched exactly on Linux AMD64. The 463.5 MiB peak RSS supports starting with one bounded OCR job. Broader print quality, handwriting and parser limits still need testing at the materials milestone.

## Phase 2 implementation · 2026-11-25

Use the standard pypdfium2 wheel to render a private page preview and Pillow to decode and re-encode images. The standard PDFium build omits V8 and XFA. Retain PDFium and bundled third-party license notices in any redistributed distribution. The ingestion worker rejects encrypted files, active content, malformed structure and oversized files/pages before publication. Each parser runs with a time and memory budget and receives only its private input, minimal runtime environment and optional offline OCR model paths. Native code isolation still depends on deployment hardening. [pypdfium2 licensing and builds](https://pypdfium2.readthedocs.io/en/stable/readme.html)

The owner approved homework entry with a subject and learning objective. Bind each capture to a paired device, a live focus session and the current policy and consent. The child confirms the question before it appears in parent review. Only a separately approved revision can enter a child's reusable sources. Keep original file bytes private and render only normalized page previews. Keep OCR candidates and their real recognition scores tied to the original revision. Manual edits create new immutable revisions. Ink receives manual transcription.

Parents may enter attributed excerpts or HTTPS citations. Treat the URL as passive metadata. Store reference text privately and use the same approval transaction as school pages. Use PostgreSQL literal matching with Unicode normalization and subject/tag/page filters. Build bounded source records containing provenance and quoted text, separate from tutor actions and session permissions.

## Deployment configuration · 2026-11-26

Use `backend/.env` and `backend/compose.yaml` with the Firebase CLI export at `app/assets/firebase.json`. Compose mounts the Admin credential and web build read-only, shares the backend image with the worker and binds the API to loopback. The Compose project name and volume names preserve existing records across the move. An OCR-enabled image build fetches the pinned Apache-2.0 RapidOCR weights, checks the hashes and stores them in the image. The parser reads them offline. [Deployment guide](../DEPLOYMENT.md) · [Model licenses](https://rapidai.github.io/RapidOCRDocs/latest/en/model_licenses/)

## Outstanding qualification

- Broader printed OCR quality still needs evaluation on representative layouts, blur, rotation and ambiguous numerals. The demo uses manual confirmation, including for handwriting and images without OCR output.
- Before deployment, record the selected host architecture, CPU, free RAM and storage, OS, Docker/Compose versions, Nginx and listeners, co-hosted load and backup destination. Qualify restart, persistence, recovery, latency and backup restore on staging. Record measured RPO/RTO and co-hosted service impact before a family pilot.

## Phase 3 local restore drill

The host backup tool encrypted a disposable two-child PostgreSQL and material snapshot in 7.7 seconds using a temporary GnuPG recipient. A new isolated stack reached readiness in 31.4 seconds after restoring the snapshot and applying a newer deletion journal. The deleted child and files were absent. The sibling’s file matched its source. The drill ran under Linux Docker, and the production host and off-host copy remain to be qualified. [Backup and restore runbook](../DEPLOYMENT.md#backup-restore-and-monitoring)
