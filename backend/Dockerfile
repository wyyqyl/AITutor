FROM ghcr.io/astral-sh/uv:0.6.8 AS uv
FROM python:3.12-slim-bookworm@sha256:82836454a795d9d75549a9e157fd08dbac6c383292cf89e99f4248a97ce6b2ff

COPY --from=uv /uv /bin/uv
WORKDIR /srv/backend
ENV UV_PYTHON_DOWNLOADS=never \
    PATH="/srv/backend/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1
COPY pyproject.toml uv.lock .python-version ./
ARG ENABLE_OCR=true
RUN if [ "$ENABLE_OCR" = "true" ]; then uv sync --locked --no-dev --extra ocr; else uv sync --locked --no-dev; fi \
    && groupadd --system app && useradd --system --gid app app
COPY app/materials/fetch_ocr_models.py app/materials/ocr_models.json /opt/ocr-setup/
RUN if [ "$ENABLE_OCR" = "true" ]; then python /opt/ocr-setup/fetch_ocr_models.py /opt/aitutor/ocr; fi
COPY alembic.ini ./
COPY alembic ./alembic
COPY data ./data
COPY app ./app
RUN install -d -m 0700 -o app -g app /var/lib/aitutor/materials
USER app
