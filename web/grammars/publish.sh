#!/usr/bin/env bash
# Fetches the grammars (fetch.sh) and uploads to R2 the files it doesn't hold yet, under
# grammars/. Needs AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY, R2_ENDPOINT and R2_BUCKET,
# which the git-nit root in ~/.dotfiles/terraform sets: mise run publish there.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
: "${R2_ENDPOINT:?}" "${R2_BUCKET:?}"
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
"$here/fetch.sh" "$dir"
s3() { aws --region auto --endpoint-url "$R2_ENDPOINT" s3api "$@"; }
for f in "$dir"/*; do
  key="grammars/$(basename "$f")"
  if s3 head-object --bucket "$R2_BUCKET" --key "$key" >/dev/null 2>&1; then continue; fi
  case "$f" in
    *.wasm) type=application/wasm ;;
    *.scm) type="text/plain; charset=utf-8" ;;
  esac
  s3 put-object --bucket "$R2_BUCKET" --key "$key" --body "$f" --content-type "$type" \
    --cache-control "public, max-age=31536000, immutable" >/dev/null
  echo "uploaded $key" >&2
done
