# docker-images

## Agents work as the owner's coworkers, in the owner's branch

Owner, 2026-12-25: «Что тут все агенты выступают моими coworkers, Писать код надо в той же ветке, где и я. Комити пушить без моего прямого указания запрещено.» Every agent is covered. In this repo it replaces the usual branch and pull request delivery.

- Edit in the branch that is checked out in the owner's working tree, so he sees the change in his IDE. Do not create or switch branches, and do not work in a separate worktree or clone.
- Do not commit or push without the owner's direct order for it. A push can publish an image (below).
- Finished work stays uncommitted; the report names the changed files.
- The tree is shared: uncommitted changes you did not make are the owner's or another agent's. Leave them as they are.

## No version pins in Dockerfiles

This is the design (owner, 2026-12-23: «Мы специально в докерфайле не храним никакие пины версии, они должны приходить извне. Так задумано.»). It holds for every Dockerfile here, including build-only stages.

- A version, tag, commit, checksum or versioned file name enters a Dockerfile only through an `ARG` without a default: `ARG BUN_VERSION` then `FROM oven/bun:${BUN_VERSION}`. No literal `FROM image:tag`, no `ARG X=1.2.3`.
- The value lives in `<image>/version.txt` or `<image>/app-version.txt` (or the workflow's `env`), and the workflow passes it as a build arg. A new `ARG` is added in all three places in the same change.
- An image without a workflow is built with `docker build $(sed 's/^/--build-arg /' version.txt) ...`.
- Dependabot covers GitHub Actions only. Do not add its `docker` ecosystem: it works on literal tags and would require them.
- BuildKit's `InvalidDefaultArgInFrom` warning is expected here. Do not silence it with a default.
- Not a pin: the `# syntax=docker/dockerfile:1.x` parser directive, which cannot read an `ARG`.

## When an image builds

Only when `<image>/version.txt` changes on a branch other than `main`; the image is published from that branch (owner, 2026-12-24: «Что-то поправили, надо проверить версию апнул изи»). No triggers on other files, the workflow itself, pull requests, tags or `main`: the repo will hold many images, and each build must be one somebody asked for.

Write every workflow this way, changing only the image name (`workflow_dispatch` may be added):

```yaml
"on":
  push:
    branches-ignore:
      - main
    paths:
      - '<image>/version.txt'
```

- The job builds and pushes unconditionally: no `if` on `main` or on pull requests.
- Removing `branches: [main]` is not enough, `main` then builds again; it takes `branches-ignore`.
- To build a change, bump the version in `<image>/version.txt` on the branch that carries it. A new image ships its own `version.txt`.
