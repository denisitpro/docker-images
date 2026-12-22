# How usage
need download actual core

* alpine - https://dl-cdn.alpinelinux.org/alpine/latest-stable/releases/x86_64/

## rattle-build

Build-only base image for projects that build on Rattle with Bazel (not a runtime image). Use it as the `FROM` of a builder stage so the toolchain is not installed on every build.

- Image: `denisitpro/rattle-build` on Docker Hub, linux/amd64, base `ubuntu:26.04`, runs as root.
- Tag: `<first 7 chars of the Rattle commit>-r<IMAGE_REV>`, e.g. `3237c14-r1` (Rattle `3237c1496bb7566637d2bacf51c67d8c984d4e56`). A published version tag is never overwritten: the workflow refuses to push an existing one, a changed image gets the next `-rN`. `<version>-<docker-images sha7>` and `latest` also exist; pin the version tag.
- Contents: Rattle tree with `.git` and the prebuilt compiler in `/opt/rattle` (`/opt/rattle/rattle/build/rattle`), Bazel 9.4.0 as `bazel`, Bun 1.3.5, git, make, curl, tar, zstd, the apt `-dev` libraries Rattle needs, and warm Bazel repository and disk caches in `/opt/bazel` wired through `/etc/bazel.bazelrc`.
- Versions and checksums: `rattle-build/version.txt`. Bump `IMAGE_REV` or the pinned versions there; the workflow `.github/workflows/rattle-build.yml` builds on every PR touching `rattle-build/**` (no push) and publishes on `main`.
- The warm module is `rattle-build/warm/`. Never build Rattle from source for this image (hours); the compiler is a prebuilt binary checked by sha256.
