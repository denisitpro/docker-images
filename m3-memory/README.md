# m3-memory image

This image installs upstream `m3-memory[postgres]` with `uv` at build time on
the official Python slim image (Debian Trixie). `version.txt` pins M3, Python,
and uv; the uv binary is not copied into the runtime image. PostgreSQL is
external; this image neither includes nor starts a database.

## Runtime contract

- Registry: `denisitpro/m3-memory`.
- Immutable release tag: `<release-version>-<7-character-commit-sha>`; the
  workflow also updates the release-version and `latest` tags.
- Runs on `linux/amd64`, as UID/GID `10001:10001`, with `HOME=/data` and
  `M3_CONFIG_ROOT=/data/.m3/config`. Persist `/data` for config, secrets, engine
  state, and any SQLite-backed data.
- Entrypoint: upstream `m3`. The default command
  `serve --host 0.0.0.0 --port 8080` listens on all IPv4 interfaces in the
  container. The pinned upstream release cannot bind `::`: it constructs an
  invalid HTTP issuer URL for the IPv6 wildcard and fails on startup.
  The MCP streamable HTTP endpoint is `/mcp`. Put TLS and any public ingress
  in front of it. M3
  requires bearer authentication and refuses to start without `M3_SERVE_TOKEN`
  in its supported secret store.
- Provide `/data/.m3/config/m3_config.toml` containing `[db]` followed by
  `backend = "postgres"`. Set the external PostgreSQL DSN and HTTP token via
  M3's secrets file at `/data/.m3/config/m3_secrets.toml`, not environment
  variables:

  ```toml
  [secrets]
  M3_PRIMARY_PG_URL = "postgresql://user:password@database.example:5432/m3"
  M3_SERVE_TOKEN = "replace-with-a-long-random-token"
  ```

  The secret file must be owned by UID 10001 and mode `0600`; M3 rejects
  group/other-readable secret files. Treat this file as sensitive. Provision it
  through the platform's secret-file mechanism and ensure its mounted ownership
  and permissions satisfy M3. The DSN and token are examples, not defaults.
  M3's `m3 secret set` and `m3 serve --generate-token` are the documented
  interactive ways to create these secrets; do not put their values in
  environment variables.

The workflow publishes on pushes to `main` that change `m3-memory/**`; Git
tags do not trigger it. Automatic builds use `M3_VERSION` from `version.txt`
as the image release tag. Manual runs can specify a different image release
tag without changing the installed M3 version.

The image deliberately does not choose a database host, credentials, token,
public hostname, TLS, or other
deployment policy. Override the command if M3 serve options such as
`--public-host` are required. No M3 setup wizard, PostgreSQL server, or installer
is run at container startup.

## Local build

From the repository root:

```sh
source m3-memory/version.txt
docker build --platform linux/amd64 -t m3-memory:local \
  --build-arg M3_VERSION="$M3_VERSION" \
  --build-arg PYTHON_VERSION="$PYTHON_VERSION" \
  --build-arg UV_VERSION="$UV_VERSION" \
  --build-arg BUILD_ID=local \
  --build-arg CI_COMMIT_SHORT_SHA="$(git rev-parse --short=7 HEAD)" \
  --build-arg CI_COMMIT_REF_NAME=local \
  --build-arg CI_COMMIT_TIMESTAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  m3-memory
```
