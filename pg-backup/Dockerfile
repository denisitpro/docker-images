ARG PG_VERSION
ARG DEBIAN_CODENAME
ARG RCLONE_VERSION
ARG RAGE_VERSION

FROM rclone/rclone:${RCLONE_VERSION} AS rclone

# pg_dump of PG_VERSION comes with the official image.
FROM postgres:${PG_VERSION}-${DEBIAN_CODENAME}

ARG RAGE_VERSION
ARG TARGETARCH

RUN apt-get update && \
    apt-get install -y --no-install-recommends curl ca-certificates && \
    rm -rf /var/lib/apt/lists/*

RUN set -eux; \
    case "$TARGETARCH" in \
      amd64) RAGE_ARCH="x86_64" ;; \
      arm64) RAGE_ARCH="arm64" ;; \
    esac; \
    curl -fsSL "https://github.com/str4d/rage/releases/download/v${RAGE_VERSION}/rage-v${RAGE_VERSION}-${RAGE_ARCH}-linux.tar.gz" \
      -o /tmp/rage.tar.gz; \
    tar -xzf /tmp/rage.tar.gz -C /tmp; \
    mv /tmp/rage/rage /tmp/rage/rage-keygen /usr/local/bin/; \
    rm -rf /tmp/rage*

COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone
COPY --chmod=0755 entrypoint.sh /usr/local/bin/pg-backup

ENTRYPOINT ["/usr/local/bin/pg-backup"]
