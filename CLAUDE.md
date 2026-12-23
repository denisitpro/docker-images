# docker-images

## No version pins in Dockerfiles

This is the design (owner, 2026-12-23: «Мы специально в докерфайле не храним никакие пины версии, они должны приходить извне. Так задумано.»). It holds for every Dockerfile here, including build-only stages.

- A version, tag, commit, checksum or versioned file name enters a Dockerfile only through an `ARG` without a default: `ARG BUN_VERSION` then `FROM oven/bun:${BUN_VERSION}`. No literal `FROM image:tag`, no `ARG X=1.2.3`.
- The value lives in `<image>/version.txt` or `<image>/app-version.txt` (or the workflow's `env`), and the workflow passes it as a build arg. A new `ARG` is added in all three places in the same change.
- An image without a workflow is built with `docker build $(sed 's/^/--build-arg /' version.txt) ...`.
- Dependabot covers GitHub Actions only. Do not add its `docker` ecosystem: it works on literal tags and would require them.
- BuildKit's `InvalidDefaultArgInFrom` warning is expected here. Do not silence it with a default.
- Not a pin: the `# syntax=docker/dockerfile:1.x` parser directive, which cannot read an `ARG`.
