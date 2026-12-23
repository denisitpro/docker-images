# syntax=docker/dockerfile:1.6
ARG PYTHON_VERSION
ARG UV_VERSION
ARG BUN_VERSION

FROM ghcr.io/astral-sh/uv:${UV_VERSION} AS uv
FROM oven/bun:${BUN_VERSION} AS bun
FROM python:${PYTHON_VERSION}-slim-trixie

ARG M3_VERSION
ARG BUILD_ID
ARG CI_COMMIT_SHORT_SHA
ARG CI_COMMIT_REF_NAME
ARG CI_COMMIT_TIMESTAMP

RUN --mount=type=bind,from=uv,source=/uv,target=/usr/local/bin/uv \
    --mount=type=bind,from=bun,source=/usr/local/bin/bun,target=/usr/local/bin/bun \
    --mount=type=bind,source=patch-instructions.ts,target=/tmp/patch-instructions.ts \
    test -n "$M3_VERSION" || { echo "M3_VERSION build arg is required" >&2; exit 1; } && \
    test -n "$BUILD_ID" || { echo "BUILD_ID build arg is required" >&2; exit 1; } && \
    test -n "$CI_COMMIT_SHORT_SHA" || { echo "CI_COMMIT_SHORT_SHA build arg is required" >&2; exit 1; } && \
    test -n "$CI_COMMIT_REF_NAME" || { echo "CI_COMMIT_REF_NAME build arg is required" >&2; exit 1; } && \
    test -n "$CI_COMMIT_TIMESTAMP" || { echo "CI_COMMIT_TIMESTAMP build arg is required" >&2; exit 1; } && \
    uv pip install --system --no-cache \
      "m3-memory[postgres]==${M3_VERSION}" && \
    bun /tmp/patch-instructions.ts "$(python -c 'import m3_memory, pathlib; print(pathlib.Path(m3_memory.__file__).parent / "bin" / "memory_bridge.py")')" && \
    groupadd --gid 10001 m3 && \
    useradd --uid 10001 --gid 10001 --create-home --home-dir /data --shell /usr/sbin/nologin m3 && \
    install -d -o 10001 -g 10001 /data /data/.m3/config /data/.m3/engine /app && \
    chown 10001:10001 /data/.m3 && \
    printf 'version: %s\ntimestamp: %s\ncommitHash: %s\nbranch: %s\nm3Version: %s\n' \
      "$BUILD_ID" "$CI_COMMIT_TIMESTAMP" "$CI_COMMIT_SHORT_SHA" "$CI_COMMIT_REF_NAME" "$M3_VERSION" > /app/version.txt

LABEL org.opencontainers.image.version="$BUILD_ID" \
      org.opencontainers.image.revision="$CI_COMMIT_SHORT_SHA" \
      org.opencontainers.image.created="$CI_COMMIT_TIMESTAMP" \
      org.opencontainers.image.source="https://github.com/denisitpro/docker-images" \
      org.opencontainers.image.title="m3-memory"

ENV HOME=/data \
    M3_CONFIG_ROOT=/data/.m3/config \
    PYTHONUNBUFFERED=1

WORKDIR /data
USER 10001:10001

RUN m3 embedder install-gpu --backend cpu && \
    m3 embedder fetch-model && \
    m3 config set embed.inproc true

EXPOSE 8080
ENTRYPOINT ["m3"]
CMD ["serve", "--host", "0.0.0.0", "--port", "8080"]
