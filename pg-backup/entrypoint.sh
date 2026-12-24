#!/usr/bin/env bash
# pg-backup: pg_dump | gzip | rage -> S3 object (rclone rcat) or a file in a mounted directory.
# Plaintext exists only in pipes. A finished-looking name appears only after every stage succeeded.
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
for name in DATABASE_URL BACKUP_NAME AGE_RECIPIENT BACKUP_DIR "${!S3_@}" "${!PG@}" "${!RCLONE_@}"; do
  [[ -z $name ]] || unquote "$name"
done

for name in DATABASE_URL BACKUP_NAME AGE_RECIPIENT; do
  [[ -n ${!name-} ]] || die "$name is not set"
done
[[ $BACKUP_NAME =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "BACKUP_NAME may hold only letters, digits, '.', '_' and '-'"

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

file="${BACKUP_NAME}_$(date -u +%Y%m%dT%H%M%SZ).sql.gz.age"
work=$(mktemp -d)
part=
cleanup() {
  rm -rf "$work"
  [[ -z $part ]] || rm -f "$part"
}
trap cleanup EXIT

s3_vars=${S3_ENDPOINT-}${S3_REGION-}${S3_BUCKET-}${S3_PREFIX-}${S3_ACCESS_KEY_ID-}${S3_SECRET_ACCESS_KEY-}
if [[ -n $s3_vars ]]; then
  # A half-set S3 config must not fall back to a directory inside a container that is about to be removed.
  for name in S3_ENDPOINT S3_BUCKET S3_ACCESS_KEY_ID S3_SECRET_ACCESS_KEY; do
    [[ -n ${!name-} ]] || die "$name is not set (required once any S3_* variable is set)"
  done
  prefix=${S3_PREFIX-}
  while [[ $prefix == /* ]]; do prefix=${prefix#/}; done
  while [[ $prefix == */ ]]; do prefix=${prefix%/}; done
  key="${prefix:+$prefix/}$file"
  target="s3://$S3_BUCKET/$key"
  export RCLONE_CONFIG=/dev/null
  export RCLONE_CONFIG_DST_TYPE=s3 RCLONE_CONFIG_DST_PROVIDER=Other
  export RCLONE_CONFIG_DST_ENDPOINT="$S3_ENDPOINT" RCLONE_CONFIG_DST_REGION="${S3_REGION-}"
  export RCLONE_CONFIG_DST_ACCESS_KEY_ID="$S3_ACCESS_KEY_ID"
  export RCLONE_CONFIG_DST_SECRET_ACCESS_KEY="$S3_SECRET_ACCESS_KEY"
  # Without this rclone creates a missing bucket, and a typo in S3_BUCKET would pass.
  export RCLONE_CONFIG_DST_NO_CHECK_BUCKET=true
else
  dir=${BACKUP_DIR:-/backup}
  [[ -d $dir ]] || die "no S3_* variables and $dir is not a directory: mount one with -v /host/path:$dir"
  dir=$(realpath "$dir")
  probe=$dir
  until [[ $probe == / ]] || mountpoint -q "$probe"; do probe=$(dirname "$probe"); done
  [[ $probe != / ]] || die "$dir is not on a mounted volume: the file would vanish with the container"
  part="$dir/.$file.part"
  target="$dir/$file"
fi

# Each stage leaves a marker only when it succeeded.
dump() { pg_dump --no-password --dbname="$url" && : >"$work/dump"; }
compress() { gzip -c && : >"$work/compress"; }
encrypt() { rage --encrypt --recipient "$AGE_RECIPIENT" && : >"$work/encrypt"; }
upload() {
  echo "$BASHPID" >"$work/upload.pid"
  exec rclone rcat "dst:$S3_BUCKET/$key" --stats 0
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

interrupted() {
  trap '' HUP INT TERM
  log "ERROR: interrupted"
  stop_upload
  exit 143
}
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
