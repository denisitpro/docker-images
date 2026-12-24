#!/usr/bin/env bash
# pg-backup: dump | gzip | rage -> S3 object (rclone rcat) or a file in a mounted directory.
# BACKUP_MODE picks the dump: pg (pg_dump), pg-all (pg_dumpall), files (tar), surreal (HTTP exports);
# upload makes no dump, it sends ready *.age files to S3.
# Plaintext exists only in pipes and, for surreal, in a tmpfs. A finished-looking name appears only
# after every stage succeeded.
set -euo pipefail

log() { printf 'pg-backup: %s\n' "$*" >&2; }
die() {
  log "ERROR: $*"
  exit 1
}

# `docker run --env-file` passes quotes literally: strip one surrounding pair.
unquote() {
  local value=${!1-}
  if [[ ${#value} -ge 2 && ($value == \"*\" || $value == \'*\') ]]; then
    printf -v "$1" '%s' "${value:1:${#value}-2}"
  fi
}
for name in BACKUP_MODE DATABASE_URL BACKUP_NAME AGE_RECIPIENT BACKUP_DIR SOURCE_DIR \
  "${!SURREAL_@}" "${!S3_@}" "${!PG@}" "${!RCLONE_@}"; do
  [[ -z $name ]] || unquote "$name"
done

mode=${BACKUP_MODE:-pg}
case $mode in
  pg | pg-all) required=DATABASE_URL ext=sql ;;
  files) required='' ext=tar ;;
  surreal) required="SURREAL_USER SURREAL_PASS" ext=tar ;;
  upload) ;;
  *) die "BACKUP_MODE must be pg, pg-all, files, surreal or upload" ;;
esac

# True when the directory is, or is inside, a volume mounted into the container.
on_volume() {
  local probe=$1
  until [[ $probe == / ]] || mountpoint -q "$probe"; do probe=$(dirname "$probe"); done
  [[ $probe != / ]]
}

setup_s3() {
  # A half-set S3 config must not fall back to a directory inside a container that is about to be removed.
  for name in S3_ENDPOINT S3_BUCKET S3_ACCESS_KEY_ID S3_SECRET_ACCESS_KEY; do
    [[ -n ${!name-} ]] || die "$name is not set (required for S3)"
  done
  prefix=${S3_PREFIX-}
  while [[ $prefix == /* ]]; do prefix=${prefix#/}; done
  while [[ $prefix == */ ]]; do prefix=${prefix%/}; done
  export RCLONE_CONFIG=/dev/null
  export RCLONE_CONFIG_DST_TYPE=s3 RCLONE_CONFIG_DST_PROVIDER=Other
  export RCLONE_CONFIG_DST_ENDPOINT="$S3_ENDPOINT" RCLONE_CONFIG_DST_REGION="${S3_REGION-}"
  export RCLONE_CONFIG_DST_ACCESS_KEY_ID="$S3_ACCESS_KEY_ID"
  export RCLONE_CONFIG_DST_SECRET_ACCESS_KEY="$S3_SECRET_ACCESS_KEY"
  # Without this rclone creates a missing bucket, and a typo in S3_BUCKET would pass.
  export RCLONE_CONFIG_DST_NO_CHECK_BUCKET=true
}

stop_upload() {
  local pid i
  [[ -s $work/upload.pid ]] || return 0
  pid=$(<"$work/upload.pid")
  # On TERM rclone aborts its multipart upload; KILL is for one that does not exit.
  kill -TERM "$pid" 2>/dev/null || return 0
  for ((i = 0; i < 80; i++)); do
    kill -0 "$pid" 2>/dev/null || return 0
    sleep 0.1
  done
  kill -KILL "$pid" 2>/dev/null || true
}

interrupted() {
  trap '' HUP INT TERM
  log "ERROR: interrupted"
  stop_upload
  exit 143
}

# Runs a command so that `docker stop` is handled at once and ends it.
interruptible() {
  "$@" &
  echo "$!" >"$work/upload.pid"
  wait "$!"
}

# True when the stored object has exactly the bytes of the file. Sizes, times and checksums are not
# trusted: an object may carry no checksum.
same_as_stored() { rclone cat "dst:$S3_BUCKET/$key" | cmp -s - "$file"; }

# Sends every ready file and goes on after a failed one. Nothing local is changed, and an object that
# already exists is never written: the bucket may forbid it.
upload_ready() {
  local dir=${BACKUP_DIR:-/backup} stored file name key failed=0 files
  [[ -d $dir ]] || die "$dir is not a directory: mount the files with -v /host/path:$dir:ro"
  dir=$(realpath "$dir")
  on_volume "$dir" || die "$dir is not on a mounted volume: mount the files with -v /host/path:$dir:ro"
  # The glob skips hidden names, so unfinished .<name>.part files are never seen.
  shopt -s nullglob
  files=("$dir"/*.age)
  ((${#files[@]} > 0)) || die "$dir holds no *.age file"
  setup_s3
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  trap interrupted HUP INT TERM
  interruptible rclone lsf --files-only "dst:$S3_BUCKET/$prefix" >"$work/stored" || die "cannot list s3://$S3_BUCKET/$prefix"
  stored=$(<"$work/stored")
  for file in "${files[@]}"; do
    name=${file##*/}
    key="${prefix:+$prefix/}$name"
    # rclone skips a symlink and still exits 0.
    if [[ -L $file || ! -f $file ]]; then
      log "ERROR: $name is not a regular file"
    elif grep -qxF -- "$name" <<<"$stored"; then
      if interruptible same_as_stored; then
        log "already stored: $name"
        continue
      fi
      log "ERROR: $name: the object in the bucket differs or cannot be read; it was not overwritten"
    elif interruptible rclone copyto --immutable --stats 0 "$file" "dst:$S3_BUCKET/$key"; then
      log "stored: $name"
      continue
    else
      log "ERROR: $name: upload failed"
    fi
    failed=$((failed + 1))
  done
  ((failed == 0)) || die "$failed of ${#files[@]} files are not stored in s3://$S3_BUCKET/$prefix"
  log "OK: ${#files[@]} files stored in s3://$S3_BUCKET/$prefix"
}

if [[ $mode == upload ]]; then
  upload_ready
  exit
fi

for name in $required BACKUP_NAME AGE_RECIPIENT; do
  [[ -n ${!name-} ]] || die "$name is not set"
done
[[ $BACKUP_NAME =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "BACKUP_NAME may hold only letters, digits, '.', '_' and '-'"

setup_pg() {
  # The password leaves the URL for PGPASSWORD, so it is never a process argument. The pattern refuses
  # anything libpq would split differently, because libpq would then quote parts of it in an error.
  url_pattern='^(postgres(ql)?://)(([^/?#@:]*)(:([^/?#@]*))?@)?([^#@]*)$'
  [[ $DATABASE_URL =~ $url_pattern ]] ||
    die "DATABASE_URL must be postgres://user:password@host[:port]/db[?params]; percent-encode @ / ? # in the password"
  scheme=${BASH_REMATCH[1]} user=${BASH_REMATCH[4]} password=${BASH_REMATCH[6]} rest=${BASH_REMATCH[7]}
  [[ ! $rest =~ [?\&]password= ]] || die "DATABASE_URL: put the password before '@', not in ?password="
  url="$scheme${user:+$user@}$rest"
  if [[ -n $password ]]; then
    password=${password//\\/\\\\}
    printf -v PGPASSWORD '%b' "${password//%/\\x}"
    export PGPASSWORD
  fi
  unset DATABASE_URL password
}

# A wrong -v path gives an empty directory, so "exists" is not enough.
setup_files() {
  local found link target
  source_dir=${SOURCE_DIR:-/source}
  [[ -d $source_dir ]] || die "$source_dir is not a directory: mount the data with -v /host/path:$source_dir:ro"
  source_dir=$(realpath "$source_dir")
  on_volume "$source_dir" || die "$source_dir is not on a mounted volume: mount the data with -v /host/path:$source_dir:ro"
  found=$(find "$source_dir" -type f -print -quit) || die "cannot read $source_dir"
  [[ -n $found ]] || die "$source_dir holds no files"
  # tar stores a link, not what it points to (a Postgres tablespace or a moved pg_wal).
  while IFS= read -r -d '' link; do
    target=$(realpath -m -- "$link")
    [[ $target == "$source_dir" || $target == "$source_dir"/* ]] ||
      die "$link points outside $source_dir: its target would be missing from the archive"
  done < <(find "$source_dir" -type l -print0)
}

setup_surreal() {
  surreal_url=${SURREAL_URL:-http://127.0.0.1:8000}
  while [[ $surreal_url == */ ]]; do surreal_url=${surreal_url%/}; done
  [[ $surreal_url =~ ^https?://[^@]+$ ]] || die "SURREAL_URL must be http(s)://host[:port] without credentials"
  [[ $SURREAL_USER != *:* ]] || die "SURREAL_USER must not hold ':'"
  [[ $SURREAL_USER$SURREAL_PASS != *[$'\r\n']* ]] || die "SURREAL_USER and SURREAL_PASS must be single lines"
  # Escaped for a quoted value in a curl config.
  surreal_auth="$SURREAL_USER:$SURREAL_PASS"
  surreal_auth=${surreal_auth//\\/\\\\}
  surreal_auth=${surreal_auth//\"/\\\"}
  unset SURREAL_PASS
  # Exports are plaintext files until tar reads them.
  [[ $(stat -f -c %T /work 2>/dev/null) == tmpfs ]] || die "/work is not a tmpfs: add --tmpfs /work"
}

case $mode in
  pg | pg-all) setup_pg ;;
  files) setup_files ;;
  surreal) setup_surreal ;;
esac

file="${BACKUP_NAME}_$(date -u +%Y%m%dT%H%M%SZ).$ext.gz.age"
work=$(mktemp -d)
stage=
part=
cleanup() {
  rm -rf "$work"
  [[ -z $stage ]] || rm -rf "$stage"
  [[ -z $part ]] || rm -f "$part"
}
trap cleanup EXIT
[[ $mode != surreal ]] || stage=$(mktemp -d /work/pg-backup.XXXXXX)

s3_vars=${S3_ENDPOINT-}${S3_REGION-}${S3_BUCKET-}${S3_PREFIX-}${S3_ACCESS_KEY_ID-}${S3_SECRET_ACCESS_KEY-}
if [[ -n $s3_vars ]]; then
  setup_s3
  key="${prefix:+$prefix/}$file"
  target="s3://$S3_BUCKET/$key"
else
  dir=${BACKUP_DIR:-/backup}
  [[ -d $dir ]] || die "no S3_* variables and $dir is not a directory: mount one with -v /host/path:$dir"
  dir=$(realpath "$dir")
  on_volume "$dir" || die "$dir is not on a mounted volume: the file would vanish with the container"
  part="$dir/.$file.part"
  target="$dir/$file"
fi

dump_pg() { pg_dump --no-password --dbname="$url"; }
# Roles and every database; the database in the URL is ignored.
dump_pg_all() { pg_dumpall --no-password --dbname="$url"; }

dump_files() {
  local rc=0
  tar --numeric-owner -C "$source_dir" -cf - . || rc=$?
  # tar exits 1 when a file changed or vanished while it was read, expected for a live data directory.
  if ((rc == 1)); then
    log "WARNING: files changed while they were read; the archive is not a point-in-time copy"
    return 0
  fi
  return "$rc"
}

# GET or POST with curl; anything but HTTP 200 fails (curl itself accepts a redirect).
surreal_request() { # output-file curl-args... url
  local out=$1 code
  shift
  code=$(curl -q -sS --connect-timeout 30 --config <(printf 'user = "%s"\n' "$surreal_auth") \
    --output "$out" --write-out '%{http_code}' "$@") || die "SurrealDB request failed: ${*: -1}"
  [[ $code == 200 ]] || die "SurrealDB answered HTTP $code to ${*: -1} (check SURREAL_USER and SURREAL_PASS)"
}

# One statement per request: /sql answers 200 even when the statement failed.
surreal_sql() { # output-file statement curl-args...
  local out=$1 query=$2 ok='"status":"OK","time":"[^"]*"(,"type":null)?[}]]$'
  shift 2
  surreal_request "$out" "$@" --header 'Accept: application/json' --data-binary "$query" "$surreal_url/sql"
  [[ $(<"$out") =~ $ok ]] || die "SurrealDB did not run '$query': $(head -c 500 "$out")"
}

# Fills the array "names". A name goes into an HTTP header and a file name, so any other character
# fails the run instead of being skipped or mangled.
surreal_names() { # info-statement key curl-args...
  local query="RETURN object::keys(($1).$2);" name='"[A-Za-z0-9_][A-Za-z0-9_.-]*"' list
  shift 2
  surreal_sql "$work/names" "$query" "$@"
  local pattern='^[[][{]"result":[[](('"$name"'(,'"$name"')*)?)],"status":"OK",'
  [[ $(<"$work/names") =~ $pattern ]] ||
    die "unsupported namespace or database name (allowed: letters, digits, '_', then also '.' and '-'): $(head -c 500 "$work/names")"
  list=${BASH_REMATCH[1]//\"/}
  IFS=, read -r -a names <<<"$list"
}

# Every database as <namespace>/<database>.surql, plus the root and namespace INFO, which no export holds.
dump_surreal() {
  local LC_ALL=C ns db count=0 names=() namespaces
  surreal_request "$work/version" "$surreal_url/version"
  # Older servers can end a failed export like a complete one.
  [[ $(<"$work/version") =~ ^surrealdb-([0-9]+)[.] ]] && ((BASH_REMATCH[1] >= 4)) ||
    die "SurrealDB 4 or newer is required, the server says: $(head -c 100 "$work/version")"
  surreal_sql "$stage/root.info.json" 'INFO FOR ROOT;'
  surreal_names 'INFO FOR ROOT' namespaces
  namespaces=("${names[@]}")
  for ns in "${namespaces[@]}"; do
    mkdir "$stage/$ns"
    surreal_sql "$stage/$ns/ns.info.json" 'INFO FOR NS;' --header "surreal-ns: $ns"
    surreal_names 'INFO FOR NS' databases --header "surreal-ns: $ns"
    for db in "${names[@]}"; do
      log "exporting $ns/$db"
      surreal_request "$stage/$ns/$db.surql" --header "surreal-ns: $ns" --header "surreal-db: $db" "$surreal_url/export"
      grep -qx 'OPTION IMPORT;' "$stage/$ns/$db.surql" || die "the answer for $ns/$db is not a SurrealDB export"
      count=$((count + 1))
    done
  done
  ((count > 0)) || die "SurrealDB lists no database"
  tar -C "$stage" -cf - .
}

# Each stage leaves a marker only when it succeeded.
dump() {
  local rc
  # Not part of a && or || list, so that set -e works inside.
  (
    set -e
    "dump_${mode//-/_}"
  )
  rc=$?
  ((rc == 0)) || return "$rc"
  : >"$work/dump"
}
compress() { gzip -c && : >"$work/compress"; }
encrypt() { rage --encrypt --recipient "$AGE_RECIPIENT" && : >"$work/encrypt"; }
upload() {
  echo "$BASHPID" >"$work/upload.pid"
  exec rclone rcat "dst:$S3_BUCKET/$key" --stats 0
}

# rclone reads end of input as "the object is complete". The gate keeps its input open until the
# earlier stages are known to be good, and stops it first when one is not.
gate() {
  if cat && [[ -e $work/dump && -e $work/compress && -e $work/encrypt ]]; then
    return 0
  fi
  until [[ -s $work/upload.pid ]]; do sleep 0.05; done
  stop_upload
  return 1
}

# The pipeline runs in the background so that `docker stop` is handled at once.
(
  set +e
  if [[ -n $s3_vars ]]; then
    dump | compress | encrypt | gate | upload
    echo "${PIPESTATUS[*]}" >"$work/status"
  else
    dump | compress | encrypt >"$part"
    echo "${PIPESTATUS[*]}" >"$work/status"
  fi
) &

trap interrupted HUP INT TERM
wait "$!" || true

stages="dump compress encrypt"
[[ -z $s3_vars ]] || stages="$stages gate upload"
read -r -a codes <"$work/status" || die "the pipeline reported no status"
for code in "${codes[@]}"; do
  [[ $code == 0 ]] || die "backup failed; exit codes of ($stages) = (${codes[*]})"
done

if [[ -z $s3_vars ]]; then
  sync "$part"
  mv -- "$part" "$target"
  part=
fi
log "OK: $target"
