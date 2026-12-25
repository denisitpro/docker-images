# How usage
need download actual core

* alpine - https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/

## Versions

Dockerfiles hold no version pins, by design: every version comes from outside as a build arg. Rule: [CLAUDE.md](CLAUDE.md).

## Image tag scheme

Every new image in this repo follows this scheme (owner, 2026-12-22: the scheme must be shared so similar projects do not invent their own). Docker Hub namespace `denisitpro`, one workflow `.github/workflows/<image>.yml`, versions in `<image>/version.txt`.

- **Upstream pinned by a commit** (no release version): version tag `<YYYYMMDD>-<sha7>-r<N>`. `YYYYMMDD` is the UTC date of the upstream commit, not the build date, so the tag shows how fresh the contents are. `sha7` is the first 7 characters of the upstream commit. `N` starts at 1 and is bumped for every rebuild of the same upstream commit (Dockerfile, toolchain or base change). Example: `20261217-3237c14-r1`. Keep the date in `version.txt` (`<NAME>_COMMIT_DATE`) next to the commit.
- **Upstream has release versions** (e.g. `m3-memory`): version tag is the upstream version.
- Always also pushed: `<version>-<sha7 of this repo's commit>` and `latest`. Consumers pin the version tag, never `latest`.
- A published version tag is never overwritten: the workflow refuses to push it again, a changed image gets the next `-rN`. A tag in an old scheme stays as it was published and is not deleted.
- A workflow runs only when `<image>/version.txt` changes on a branch other than `main`, and publishes from that branch. Nothing builds on `main`, on a pull request or on a tag. To build a change, bump the version in that file.

## hen-hex-rust

Rust build and test pod for the Hex forks: `denisitpro/hen-hex-rust`, linux/amd64, `FROM denisitpro/agent-pod` (Ubuntu).

Its tags differ from the scheme above, so that an update needs no CI edit (owner, 2026-12-25):

- Immutable: `<RUST_VERSION>-trixie-<sha7 of this repo's commit>`, never overwritten.
- Mutable: `<RUST_VERSION>-trixie` and `latest`, moved to every new build. `trixie` names the Debian of the Rust builder stage, not of the image.
- To build: change `hen-hex-rust/version.txt` (a version, or bump `IMAGE_REV` when only other files changed) and push a branch other than `main`.

## rattle-build

Build-only base image for projects that build on Rattle with Bazel (not a runtime image). Use it as the `FROM` of a builder stage so the toolchain is not installed on every build.

- Image: `denisitpro/rattle-build` on Docker Hub, linux/amd64, base `ubuntu:26.04`, runs as root.
- Tag: see "Image tag scheme"; e.g. `20261217-3237c14-r1` (Rattle `3237c1496bb7566637d2bacf51c67d8c984d4e56`, committed 2026-12-17). `3237c14-r1` is the first tag, published before the date was added; it stays and points at the same Rattle commit. Pin the version tag.
- Contents: Rattle tree with `.git` and the prebuilt compiler in `/opt/rattle` (`/opt/rattle/rattle/build/rattle`), Bazel 9.4.0 as `bazel`, Bun 1.3.5, git, make, curl, tar, zstd, the apt `-dev` libraries Rattle needs, and warm Bazel repository and disk caches in `/opt/bazel` wired through `/etc/bazel.bazelrc`.
- Versions and checksums: `rattle-build/version.txt`. Bump `IMAGE_REV` or the pinned versions there; the workflow `.github/workflows/rattle-build.yml` builds and publishes when `rattle-build/version.txt` changes on a branch.
- The warm module is `rattle-build/warm/`. Never build Rattle from source for this image (hours); the compiler is a prebuilt binary checked by sha256.
