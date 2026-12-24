# pg-backup

`denisitpro/pg-backup`: one `docker run` is the whole Postgres backup. `pg_dump | gzip | rage` (age encryption) streams to any S3-compatible storage, or to a file in a mounted directory. No plaintext dump touches a disk; the host needs only Docker. linux/amd64 and linux/arm64. Forked from `rclone-rage`, Postgres only, on the official `postgres` image; `rclone` is copied from its official image.

Result: `<BACKUP_NAME>_<UTC YYYYMMDDTHHMMSSZ>.sql.gz.age`, a plain-SQL dump of the one database in the URL (no roles or other globals).

## Environment

| Variable | Meaning |
|---|---|
| `DATABASE_URL` | `postgres://user:password@host[:port]/db[?sslmode=...]`. Percent-encode `@ / ? #` in the password. |
| `BACKUP_NAME` | File name start: letters, digits, `.`, `_`, `-`. |
| `AGE_RECIPIENT` | age public key (`age1...`). The private key never goes into the container. |
| `S3_ENDPOINT` | e.g. `https://s3.example.com` |
| `S3_BUCKET` | Must exist; it is not created. |
| `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | Keys for the bucket. |
| `S3_REGION`, `S3_PREFIX` | Optional. |
| `BACKUP_DIR` | Directory mode only, default `/backup`. |

Any `S3_*` variable selects S3 mode, and then endpoint, bucket and both keys are required. With none set the file goes to `BACKUP_DIR`, which must be on a mounted volume.

One pair of quotes around a value is removed (`docker run --env-file` passes them through). `PG*` (libpq) and `RCLONE_*` variables are passed on to the tools.

## Run

```bash
# to S3 (server cron or laptop)
docker run --rm --env-file backup.env denisitpro/pg-backup:19.0-r1

# to a local directory (no S3_* in the env file)
docker run --rm --env-file backup.env --user "$(id -u):$(id -g)" -v "$PWD/backup:/backup" denisitpro/pg-backup:19.0-r1
```

Exit code is 0 only when the whole object or file is written. A failed run leaves no file or object under a backup name.

## IPv6-only database hosts (e.g. Supabase direct connection)

The default Docker network is IPv4 only. Add to `docker run`:

- Linux: `--network host` (the host itself needs IPv6).
- macOS: once `docker network create --ipv6 pg-backup-v6`, then `--network pg-backup-v6`. Checked on OrbStack; Docker Desktop not checked.

## Restore

```bash
rage --decrypt -i key.txt NAME.sql.gz.age | gunzip | psql -v ON_ERROR_STOP=1 -d "$TARGET_DATABASE_URL"
```

## Known limits

- The dump size is unknown in advance, so rclone's default 5 MiB parts cap an S3 object near 48 GiB; set `RCLONE_S3_CHUNK_SIZE=64M` above that.
- A container killed with SIGKILL or a power loss can leave a hidden `.<name>.part` file, or an unfinished multipart upload in the bucket (not an object). A lifecycle rule that aborts unfinished uploads removes the latter.
- `pg_dump` refuses a server with a newer major version than the client.
- A dump made by the version 19 client is not guaranteed to load into an older server.

## Versions and build

Versions are in `version.txt`; the Dockerfile has no defaults. Image tag: `<PG_VERSION>-r<IMAGE_REV>`, plus `-<sha7>` of this repo's commit and `latest`. Bump `IMAGE_REV` for any change with the same `PG_VERSION`: a published tag is never overwritten.

```bash
docker build $(sed 's/^/--build-arg /' version.txt) -t pg-backup:local .
```

The workflow runs only when `version.txt` changes on a branch other than `main`, and pushes to Docker Hub from that branch.
