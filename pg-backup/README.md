# pg-backup

`denisitpro/pg-backup`: one `docker run` is one whole backup, made for plain cron. `dump | gzip | rage` (age encryption) streams to any S3-compatible storage, or to a file in a mounted directory; `upload` sends ready files to S3 later. The host needs only Docker. linux/amd64 and linux/arm64. Forked from `rclone-rage`, on the official `postgres` image; `rclone` is copied from its official image.

Result: `<BACKUP_NAME>_<UTC YYYYMMDDTHHMMSSZ>.<sql|tar>.gz.age`. The name does not record the mode: give each job its own `BACKUP_NAME`.

| `BACKUP_MODE` | Archives | Result |
|---|---|---|
| unset or `pg` | the one database in `DATABASE_URL`, no roles or other globals (`pg_dump`) | `.sql.gz.age` |
| `pg-all` | the whole instance: roles and databases (`pg_dumpall`); needs a superuser; the database in the URL is ignored | `.sql.gz.age` |
| `files` | the content of a mounted directory (`tar`): Postgres data copied live, or SurrealDB data with the server stopped | `.tar.gz.age` |
| `surreal` | a whole SurrealDB 4+ instance over HTTP: `root.info.json`, `<ns>/ns.info.json`, `<ns>/<db>.surql` | `.tar.gz.age` |
| `upload` | nothing: sends the ready `*.age` files of a mounted directory to S3 | the same names |

Exit code is 0 only when the whole object or file is written. A failed run leaves no file or object under a backup name; a failed `upload` may have stored some of its files, complete.

## Environment

| Variable | Meaning |
|---|---|
| `BACKUP_MODE` | `pg` (default), `pg-all`, `files`, `surreal`, `upload`. |
| `BACKUP_NAME` | File name start: letters, digits, `.`, `_`, `-`. Not used by `upload`. |
| `AGE_RECIPIENT` | age public key (`age1...`). The private key never goes into the container. Not used by `upload`. |
| `DATABASE_URL` | `pg`, `pg-all`: `postgres://user:password@host[:port]/db[?sslmode=...]`. Percent-encode `@ / ? #` in the password. |
| `SOURCE_DIR` | `files`: directory inside the container, default `/source`. |
| `SURREAL_URL` | `surreal`: default `http://127.0.0.1:8000`, no credentials in it. |
| `SURREAL_USER`, `SURREAL_PASS` | `surreal`: a root user. |
| `S3_ENDPOINT` | e.g. `https://s3.example.com` |
| `S3_BUCKET` | Must exist; it is not created. |
| `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | Keys for the bucket. |
| `S3_REGION`, `S3_PREFIX` | Optional. |
| `BACKUP_DIR` | Directory output and `upload`, default `/backup`. |

Any `S3_*` variable selects S3 mode, and then endpoint, bucket and both keys are required. With none set the file goes to `BACKUP_DIR`, which must be on a mounted volume. `upload` always requires them.

One pair of quotes around a value is removed (`docker run --env-file` passes them through). `PG*` (libpq) and `RCLONE_*` variables are passed on to the tools. Database passwords never become process arguments.

## Run

`backup.env` holds the variables above; the examples upload to S3. For a local file leave `S3_*` out and add `-v "$PWD/backup:/backup"`. All `S3_*` may live in a second `--env-file`.

```bash
# pg: one database (add --user "$(id -u):$(id -g)" to own a local file)
docker run --rm --env-file backup.env denisitpro/pg-backup:19.0-r4

# pg-all: whole Postgres instance
docker run --rm --env-file backup.env -e BACKUP_MODE=pg-all denisitpro/pg-backup:19.0-r4

# files: run as root (the default) so the database's files are readable
docker run --rm --env-file backup.env -e BACKUP_MODE=files -v /srv/db-data:/source:ro denisitpro/pg-backup:19.0-r4

# surreal: --tmpfs /work is required; --network host reaches a server on the host's 127.0.0.1:8000
docker run --rm --env-file backup.env -e BACKUP_MODE=surreal --network host --tmpfs /work denisitpro/pg-backup:19.0-r4
```

`files`:

- Fails when the source is missing, not on a mounted volume, holds no regular file, holds a symlink that points outside it (Postgres tablespaces, a moved `pg_wal`), or a file cannot be read.
- Files that change or vanish while read (tar exit 1) are accepted with a `WARNING`.
- Stopping and starting a server is the caller's job.

`surreal`:

- The exports lie in `/work` (RAM) until the archive is written: they must fit in the tmpfs (`--tmpfs /work:size=2g`; Docker's default is half of the RAM).
- A namespace or database name may hold only ASCII letters, digits, `_`, and after the first character `.` and `-`. Any other name fails the run.
- Also fails on: a server older than 4, any HTTP status but 200, a failed statement, an interrupted export, no database at all.

## Short downtime: local file first, then `upload`

A server stopped for a `files` copy must not wait for S3. `backup.env` holds no `S3_*` here, `s3.env` holds them.

```bash
docker stop db
docker run --rm --env-file backup.env -e BACKUP_MODE=files -v /srv/db-data:/source:ro -v /spool:/backup denisitpro/pg-backup:19.0-r4
docker start db   # also after a failed copy
docker run --rm --env-file s3.env -e BACKUP_MODE=upload -v /spool:/backup:ro denisitpro/pg-backup:19.0-r4
```

`upload`:

- Sends every `*.age` file directly in `BACKUP_DIR` to `S3_BUCKET/S3_PREFIX` under its own name. Hidden names (so every `.<name>.part`) and subdirectories are skipped. It deletes and changes nothing locally: removing files after exit 0 is the caller's job.
- Exit 0 only when every file is stored. Also fails on: no `*.age` file, a directory that is missing or not on a mounted volume, a `*.age` name that is not a regular file (symlink).
- A failed file does not stop the others; run it again.
- An existing object is never overwritten. It is downloaded and compared byte by byte: equal counts as stored, anything else fails. Files left in the directory are downloaded again on every run.
- The key must be allowed to list and read, not only write.

## IPv6-only database hosts (e.g. Supabase direct connection)

The default Docker network is IPv4 only. Add to `docker run`:

- Linux: `--network host` (the host itself needs IPv6).
- macOS: once `docker network create --ipv6 pg-backup-v6`, then `--network pg-backup-v6`. Checked on OrbStack; Docker Desktop not checked.

## Restore

`key.txt` is the age private key.

### pg

```bash
rage --decrypt -i key.txt NAME.sql.gz.age | gunzip | psql -v ON_ERROR_STOP=1 -d "$TARGET_DATABASE_URL"
```

Not restored: roles, other databases.

### pg-all

Into an empty instance in a container named `restore-pg`:

```bash
rage --decrypt -i key.txt NAME.sql.gz.age | gunzip | docker exec -i restore-pg psql -U postgres -d postgres
```

- Expected error, one: `role "postgres" already exists`. So `ON_ERROR_STOP` cannot be used; read the errors.
- The dump changes the `postgres` password to the source's and then reconnects. Over TCP with another password the restore stops there; the local socket (above) does not ask.
- Not restored: server configuration (`postgresql.conf`, `pg_hba.conf`), databases with `ALLOW_CONNECTIONS false` (they are not in the dump).

### files

Into an empty volume or directory, with no server running on it:

```bash
rage --decrypt -i key.txt NAME.tar.gz.age | docker run --rm -i -v restore-data:/restore --entrypoint tar denisitpro/pg-backup:19.0-r4 --numeric-owner -xzpf - -C /restore
```

Then start the same server version on it. A SurrealDB copy taken with the server stopped is complete. A live Postgres copy is not a point-in-time copy: it may start, or it may not; it does not replace a dump.

### surreal

Unpack, then for every `<ns>/<db>.surql` define the namespace and database and import. `NS`, `DB` and `SURREAL_PASS` are set in the shell:

```bash
mkdir surreal && rage --decrypt -i key.txt NAME.tar.gz.age | tar -xzf - -C surreal && cd surreal
curl -sS --fail -u "root:$SURREAL_PASS" -H "Accept: application/json" --data-binary "DEFINE NAMESPACE IF NOT EXISTS \`$NS\`; USE NS \`$NS\`; DEFINE DATABASE IF NOT EXISTS \`$DB\`;" http://127.0.0.1:8000/sql
curl -sS -u "root:$SURREAL_PASS" -H "Accept: application/json" -H "surreal-ns: $NS" -H "surreal-db: $DB" --data-binary "@$NS/$DB.surql" http://127.0.0.1:8000/import
```

- Define first: an export holds no namespace or database definition. The original `DEFINE` statements are in `root.info.json` and `ns.info.json`.
- Read the import answer: it lists each failed statement (HTTP 422) and applies the others.
- Not restored: access method keys (exported as `[REDACTED]`, so every `DEFINE ACCESS` fails: define it again with its key); root and namespace users (their hashes are redacted, create them again). Database users and their passwords are restored.
- ML models and the files inside buckets are not part of an export (read from the 4.0.2 source, not tested).

## Known limits

- Dump modes: the size is unknown in advance, so rclone's default 5 MiB parts cap an S3 object near 48 GiB; set `RCLONE_S3_CHUNK_SIZE=64M` above that.
- A container killed with SIGKILL or a power loss can leave a hidden `.<name>.part` file, or an unfinished multipart upload in the bucket (not an object). A lifecycle rule that aborts unfinished uploads removes the latter.
- `pg_dump` refuses a server with a newer major version than the client.
- A dump made by the version 19 client is not guaranteed to load into an older server.
- `surreal` exports the databases one after another: they are not from one point in time.
- A truncated export is detected only because the server aborts the HTTP response when an export fails (read in the SurrealDB 4.0.2 source; 4.1 sources are not published).

## Versions and build

Versions are in `version.txt`; the Dockerfile has no defaults. Image tag: `<PG_VERSION>-r<IMAGE_REV>`, plus `-<sha7>` of this repo's commit and `latest`. Bump `IMAGE_REV` for any change with the same `PG_VERSION`: a published tag is never overwritten.

```bash
docker build $(sed 's/^/--build-arg /' version.txt) -t pg-backup:local .
```

The workflow runs only when `version.txt` changes on a branch other than `main`, and pushes to Docker Hub from that branch.
