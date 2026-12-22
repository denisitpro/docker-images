---
name: ci-secrets-not-a-build-criterion
description: Docker Hub / Actions secrets are the owner's; whether they work is never a criterion for "the image built"
metadata:
  type: feedback
---

Whether the repo's Actions secrets (`DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`) exist or work is not checked and is not a criterion for "the image built". The criterion is the build plus the image verification step of the workflow being green.

**Why:** owner, 2026-12-22, verbatim: «Пометь себе на уровне докета репы, что ты не проверяешь секрет для тебя является критерием проверки собрался образ или нет. За секреты отвечаю я.»

**How to apply:** do not list secrets as "unverified" or as a risk in reports, and do not inspect them. If a Push step fails on authentication, report the failing line as it is and leave the secret to the owner.
