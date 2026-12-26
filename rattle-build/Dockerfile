# syntax=docker/dockerfile:1.6
ARG UBUNTU_VERSION
ARG RCLONE_VERSION

FROM rclone/rclone:${RCLONE_VERSION} AS rclone

FROM ubuntu:${UBUNTU_VERSION}

ARG RATTLE_COMMIT
ARG RATTLE_BIN_URL
ARG RATTLE_BIN_SHA256
ARG BAZEL_VERSION
ARG BAZEL_SHA256
ARG BUN_VERSION
ARG BUN_SHA256
ARG BUILD_ID
ARG CI_COMMIT_SHORT_SHA
ARG CI_COMMIT_REF_NAME
ARG CI_COMMIT_TIMESTAMP

ENV DEBIAN_FRONTEND=noninteractive

RUN for v in RATTLE_COMMIT RATTLE_BIN_URL RATTLE_BIN_SHA256 BAZEL_VERSION BAZEL_SHA256 BUN_VERSION BUN_SHA256 BUILD_ID CI_COMMIT_SHORT_SHA CI_COMMIT_REF_NAME CI_COMMIT_TIMESTAMP; do \
      eval "test -n \"\$$v\"" || { echo "$v build arg is required" >&2; exit 1; }; \
    done && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
      build-essential pkg-config git make curl ca-certificates tar zstd unzip \
      libpq-dev libcurl4-openssl-dev libssl-dev libjson-c-dev libopendkim-dev \
      libc-ares-dev libgmime-3.0-dev libsqlite3-dev && \
    rm -rf /var/lib/apt/lists/*

COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone

RUN curl -fsSL -o /usr/local/bin/bazel \
      "https://github.com/bazelbuild/bazel/releases/download/${BAZEL_VERSION}/bazel-${BAZEL_VERSION}-linux-x86_64" && \
    echo "${BAZEL_SHA256}  /usr/local/bin/bazel" | sha256sum -c - && \
    chmod 0755 /usr/local/bin/bazel && \
    curl -fsSL -o /tmp/bun.zip \
      "https://github.com/oven-sh/bun/releases/download/bun-v${BUN_VERSION}/bun-linux-x64.zip" && \
    echo "${BUN_SHA256}  /tmp/bun.zip" | sha256sum -c - && \
    unzip -q -j /tmp/bun.zip 'bun-linux-x64/bun' -d /usr/local/bin && \
    chmod 0755 /usr/local/bin/bun && \
    rm /tmp/bun.zip

RUN git config --system --add safe.directory '*' && \
    git init -q /opt/rattle && \
    git -C /opt/rattle remote add origin https://github.com/anthropics/rattle.git && \
    git -C /opt/rattle fetch -q --depth 1 origin "${RATTLE_COMMIT}" && \
    git -C /opt/rattle -c advice.detachedHead=false checkout -q FETCH_HEAD && \
    test "$(git -C /opt/rattle rev-parse HEAD)" = "${RATTLE_COMMIT}" && \
    mkdir -p /opt/rattle/rattle/build /tmp/rattle-dl && \
    curl -fsSL -o /tmp/rattle-dl/rattle.tar.gz "${RATTLE_BIN_URL}" && \
    tar -xzf /tmp/rattle-dl/rattle.tar.gz -C /tmp/rattle-dl rattle && \
    echo "${RATTLE_BIN_SHA256}  /tmp/rattle-dl/rattle" | sha256sum -c - && \
    install -m 0755 /tmp/rattle-dl/rattle /opt/rattle/rattle/build/rattle && \
    rm -rf /tmp/rattle-dl && \
    test -z "$(git -C /opt/rattle status --porcelain)"

RUN mkdir -p /opt/bazel/repo-cache /opt/bazel/disk-cache && \
    printf '%s\n' \
      'common --repository_cache=/opt/bazel/repo-cache' \
      'common --disk_cache=/opt/bazel/disk-cache' > /etc/bazel.bazelrc

COPY warm /tmp/warm
RUN cd /tmp/warm && bazel build //:warm && \
    { bazel shutdown || true; } && \
    cd / && rm -rf /tmp/warm /root/.cache/bazel && \
    test -z "$(git -C /opt/rattle status --porcelain)" && \
    printf 'version: %s\ntimestamp: %s\ncommitHash: %s\nbranch: %s\nrattleCommit: %s\n' \
      "$BUILD_ID" "$CI_COMMIT_TIMESTAMP" "$CI_COMMIT_SHORT_SHA" "$CI_COMMIT_REF_NAME" "$RATTLE_COMMIT" > /opt/rattle-build-version.txt

LABEL org.opencontainers.image.version="$BUILD_ID" \
      org.opencontainers.image.revision="$CI_COMMIT_SHORT_SHA" \
      org.opencontainers.image.created="$CI_COMMIT_TIMESTAMP" \
      org.opencontainers.image.source="https://github.com/denisitpro/docker-images" \
      org.opencontainers.image.title="rattle-build"

WORKDIR /work
