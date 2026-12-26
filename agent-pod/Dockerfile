# syntax=docker/dockerfile:1.6
ARG UBUNTU_IMAGE_VERSION
ARG BUN_VERSION
ARG YQ_VERSION
ARG RCLONE_VERSION

FROM oven/bun:${BUN_VERSION} AS bun
FROM mikefarah/yq:${YQ_VERSION} AS yq
FROM rclone/rclone:${RCLONE_VERSION} AS rclone

# The image is Ubuntu plus what the steps below add: the Ubuntu archive, three binaries copied from their official
# images, and official releases.
FROM ubuntu:${UBUNTU_IMAGE_VERSION}
ARG TARGETARCH
ARG CUE_VERSION
ARG KUBECTL_VERSION
ARG GH_VERSION
ARG CODEX_VERSION
ARG RTK_VERSION
RUN : "${TARGETARCH:?}" "${CUE_VERSION:?}" "${KUBECTL_VERSION:?}" "${GH_VERSION:?}" "${CODEX_VERSION:?}" "${RTK_VERSION:?}"

# apt, from the Ubuntu archive. The pod is not root; its user has passwordless sudo, so `sudo apt-get update` and
# `sudo apt-get install` work in a running pod. What they add is lost when the container restarts.
#   sudo                          installing packages in a running pod
#   ca-certificates, curl, wget   HTTPS
#   git, openssh-client           clone, commit, push
#   make, python3, patch          repository targets, scripts met on the way, diffs
#   jq, ripgrep, fd-find, file, tree, less, nano   reading, searching and editing; the rules' status line calls jq
#   zip, unzip, xz-utils, zstd, rsync              archives and copies
#   procps, htop, lsof            ps, top, pkill, open files: watch and stop what the agents started
#   iproute2, iputils-ping, bind9-dnsutils, netcat-openbsd         ss, ip, ping, dig, nc
#   tmux                          the session survives a dropped kubectl exec
#   tini                          PID 1: reaps orphans and stops on SIGTERM
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    bind9-dnsutils \
    ca-certificates \
    curl \
    fd-find \
    file \
    git \
    htop \
    iproute2 \
    iputils-ping \
    jq \
    less \
    lsof \
    make \
    nano \
    netcat-openbsd \
    openssh-client \
    patch \
    procps \
    python3 \
    ripgrep \
    rsync \
    sudo \
    tini \
    tmux \
    tree \
    unzip \
    wget \
    xz-utils \
    zip \
    zstd && \
    ln -s /usr/bin/fdfind /usr/local/bin/fd && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

# Bun runs the rules' hooks and installer. yq is the one the rules' machines have, not Ubuntu's package of that name.
# rclone copies files to and from object storage.
COPY --from=bun /usr/local/bin/bun /usr/local/bin/bun
COPY --from=yq /usr/bin/yq /usr/local/bin/yq
COPY --from=rclone /usr/local/bin/rclone /usr/local/bin/rclone

# cue: the rules' hook on every agent launch calls it and blocks the launch without it. Same step as
# agent-runner/Dockerfile: the release has no checksums file, so the sha256 of both archives is in cue-checksums.txt;
# a CUE_VERSION without a matching line fails the build.
COPY cue-checksums.txt /tmp/cue-checksums.txt
RUN set -eu; \
    asset="cue_${CUE_VERSION}_linux_${TARGETARCH}.tar.gz"; \
    cd /tmp; \
    curl -fsSLO "https://github.com/cue-lang/cue/releases/download/${CUE_VERSION}/${asset}"; \
    grep -E "  ${asset}\$" cue-checksums.txt > checksum.txt; \
    sha256sum -c checksum.txt; \
    tar -xzf "${asset}" cue; \
    install -m 0755 cue /usr/local/bin/cue; \
    rm -f "${asset}" cue checksum.txt cue-checksums.txt; \
    cue version

# kubectl, from dl.k8s.io: the orchestrator drives the cluster with it. sha256 from the file published beside it.
RUN set -eu; \
    cd /tmp; \
    curl -fsSLO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl"; \
    curl -fsSLO "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl.sha256"; \
    echo "$(cat kubectl.sha256)  kubectl" | sha256sum --check; \
    install -m 0755 kubectl /usr/local/bin/kubectl; \
    rm -f kubectl kubectl.sha256

# gh, from github.com/cli/cli: clone, PRs, issues and git credentials. sha256 from the release's checksums file.
RUN set -eu; \
    ver="${GH_VERSION#v}"; \
    base="https://github.com/cli/cli/releases/download/${GH_VERSION}"; \
    asset="gh_${ver}_linux_${TARGETARCH}.tar.gz"; \
    cd /tmp; \
    curl -fsSLO "${base}/${asset}"; \
    curl -fsSL "${base}/gh_${ver}_checksums.txt" | grep -E "  ${asset}\$" > checksum.txt; \
    sha256sum -c checksum.txt; \
    tar -xzf "${asset}" "gh_${ver}_linux_${TARGETARCH}/bin/gh"; \
    install -m 0755 "gh_${ver}_linux_${TARGETARCH}/bin/gh" /usr/local/bin/gh; \
    rm -rf /tmp/gh_* /tmp/checksum.txt

# rtk, from github.com/rtk-ai/rtk: the rules run `rtk hook claude` on every Bash call of Claude Code.
# Static musl build, sha256 from the release's checksums.txt.
RUN set -eu; \
    case "${TARGETARCH}" in \
      amd64) rust_arch=x86_64 ;; \
      arm64) rust_arch=aarch64 ;; \
      *) echo "ERROR: unsupported TARGETARCH ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    base="https://github.com/rtk-ai/rtk/releases/download/${RTK_VERSION}"; \
    asset="rtk-${rust_arch}-unknown-linux-musl.tar.gz"; \
    cd /tmp; \
    curl -fsSLO "${base}/${asset}"; \
    curl -fsSL "${base}/checksums.txt" | grep -E "  ${asset}\$" > checksum.txt; \
    sha256sum -c checksum.txt; \
    tar -xzf "${asset}" rtk; \
    install -m 0755 rtk /usr/local/bin/rtk; \
    rm -f "${asset}" rtk checksum.txt; \
    rtk --version

# Codex CLI, from github.com/openai/codex: one of the two agents. Apache-2.0, so it is baked in with its LICENSE and
# NOTICE; the voice runtime is left out, a pod has no audio. sha256 from the release's codex-package_SHA256SUMS.
RUN set -eu; \
    case "${TARGETARCH}" in \
      amd64) rust_arch=x86_64 ;; \
      arm64) rust_arch=aarch64 ;; \
      *) echo "ERROR: unsupported TARGETARCH ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    tag="rust-v${CODEX_VERSION}"; \
    base="https://github.com/openai/codex/releases/download/${tag}"; \
    asset="codex-package-${rust_arch}-unknown-linux-musl.tar.gz"; \
    cd /tmp; \
    curl -fsSLO "${base}/${asset}"; \
    curl -fsSL "${base}/codex-package_SHA256SUMS" | grep -E "  ${asset}\$" > checksum.txt; \
    sha256sum -c checksum.txt; \
    mkdir -p /opt/codex; \
    tar -xzf "${asset}" --no-same-owner --exclude=codex-resources/voice -C /opt/codex; \
    for f in LICENSE NOTICE; do curl -fsSL -o "/opt/codex/${f}" "https://raw.githubusercontent.com/openai/codex/${tag}/${f}"; done; \
    ln -s /opt/codex/bin/codex /usr/local/bin/codex; \
    rm -f "${asset}" checksum.txt; \
    codex --version

# tmux.conf sets the history size and the terminal type. Claude Code is not here (all rights reserved, the image is
# public): the rules' installer fetches it at run time, `bun install.ts --tools`.
COPY tmux.conf /etc/tmux.conf

# Non-root, numeric uid:gid (the kubelet verifies runAsNonRoot only for a numeric user). The pod mounts its disk
# over HOME, so the home directory is created empty and config lives under /etc.
RUN groupadd --gid 10001 runner && \
    useradd --uid 10001 --gid 10001 --no-create-home --home-dir /home/runner --shell /bin/bash runner && \
    install -d -o runner -g runner /home/runner && \
    echo 'runner ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/runner && \
    chmod 0440 /etc/sudoers.d/runner

ENV HOME=/home/runner \
    LANG=C.UTF-8 \
    EDITOR=nano \
    PATH=/home/runner/.local/bin:/home/runner/.bun/bin:$PATH
WORKDIR /home/runner
USER 10001:10001
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["sleep", "infinity"]
