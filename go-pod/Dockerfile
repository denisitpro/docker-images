# syntax=docker/dockerfile:1.6
ARG GO_VERSION
ARG BUN_VERSION

# bun: same step as agent-runner/Dockerfile. Agents publish their commits with a Bun script
# (git-publish-api.ts, GitHub GraphQL createCommitOnBranch) instead of git push (dotfiles#446).
FROM oven/bun:${BUN_VERSION} AS bun

FROM golang:${GO_VERSION}-trixie AS final
ARG TARGETARCH
ARG GO_VERSION
ARG GOLANGCI_LINT_VERSION
ARG GOVULNCHECK_VERSION
ARG CUE_VERSION

# cue: same step as agent-runner/Dockerfile. Release archive (amd64, arm64). The release has no checksums file, so the sha256 of both archives is pinned in
# cue-checksums.txt (sha256sum format, names carry the version); a CUE_VERSION without a matching line fails the build.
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

# Prebuilt release binary, sha256 taken from the release's checksums file (asset picked by TARGETARCH: amd64, arm64).
# golangci-lint refuses a module whose go.mod `go` directive is newer than the Go it was built with, so the build
# fails when the binary's built-with Go (major.minor) is older than GO_VERSION's: a patch difference is not enforced by golangci-lint
# (verified: a binary built with go1.27.0 lints a module with `go 1.27.4` in golang:1.27.4).
RUN set -eu; \
    ver="${GOLANGCI_LINT_VERSION#v}"; \
    base="https://github.com/golangci/golangci-lint/releases/download/${GOLANGCI_LINT_VERSION}"; \
    asset="golangci-lint-${ver}-linux-${TARGETARCH}.tar.gz"; \
    cd /tmp; \
    curl -fsSLO "${base}/${asset}"; \
    curl -fsSL "${base}/golangci-lint-${ver}-checksums.txt" | grep -E "  ${asset}\$" > checksum.txt; \
    sha256sum -c checksum.txt; \
    tar -xzf "${asset}" "golangci-lint-${ver}-linux-${TARGETARCH}/golangci-lint"; \
    install -m 0755 "golangci-lint-${ver}-linux-${TARGETARCH}/golangci-lint" /usr/local/bin/golangci-lint; \
    rm -rf /tmp/golangci-lint-* /tmp/checksum.txt; \
    built="$(golangci-lint --version | sed -n 's/.* built with go\([0-9][0-9.]*\).*/\1/p')"; \
    [ -n "$built" ] || { echo "ERROR: cannot read the built-with Go from: $(golangci-lint --version)" >&2; exit 1; }; \
    minor() { echo "$1" | cut -d. -f1,2; }; \
    oldest="$(printf '%s\n%s\n' "$(minor "$built")" "$(minor "${GO_VERSION}")" | sort -V | head -n1)"; \
    if [ "$(minor "$built")" != "$(minor "${GO_VERSION}")" ] && [ "$oldest" = "$(minor "$built")" ]; then \
      echo "ERROR: golangci-lint ${GOLANGCI_LINT_VERSION} is built with go${built}, older than GO_VERSION ${GO_VERSION}; it would refuse go.mod files with go ${GO_VERSION%.*}. Use a golangci-lint release built with Go >= ${GO_VERSION%.*} (app-version.txt) or drop this Go version (go-versions.txt)." >&2; \
      exit 1; \
    fi

# GNU patch: Debian package (no upstream release binaries with checksums). Needed by terminator
# `make third-party` (and anything that depends on it) to apply patches to pinned module copies.
# netcat-openbsd: `nc` for readiness probes and ad-hoc port checks inside agent pods.
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
    patch \
    netcat-openbsd && \
    apt-get clean && \
    rm -rf /var/lib/apt/lists/*

COPY --from=bun /usr/local/bin/bun /usr/local/bin/bun

# Installed in this stage without overrides, so the module and build caches stay in the image and
# `go run golang.org/x/vuln/cmd/govulncheck@<same version>` (the repos' `make vuln`) is served from the cache (only a module lookup goes to the network).
# govulncheck publishes no release binaries (golang/vuln has no release assets), so it stays a go install.
RUN go install golang.org/x/vuln/cmd/govulncheck@${GOVULNCHECK_VERSION}
