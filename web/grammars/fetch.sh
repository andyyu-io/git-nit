#!/usr/bin/env bash
# Downloads the grammars manifest.json names into OUT, each file named by its SHA-256
# (<hash>.wasm, <hash>.scm; a language's highlight queries are joined in the order
# listed), and writes ../src/grammars.lock.json, which maps each language to its files.
# The names change whenever the content does, so the files can be cached forever.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
out="${1:?usage: fetch.sh OUT}"
mkdir -p "$out"

sha() { if command -v sha256sum >/dev/null; then sha256sum "$1"; else shasum -a 256 "$1"; fi | cut -d' ' -f1; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
lock="{}"
n=$(jq '.languages | length' "$here/manifest.json")
for i in $(seq 0 $((n - 1))); do
  lang=$(jq -c ".languages[$i]" "$here/manifest.json")
  name=$(jq -r .name <<<"$lang")
  url=$(jq -r '.wasm | "https://github.com/\(.repo)/releases/download/\(.tag)/\(.asset)"' <<<"$lang")
  curl -fsSL "$url" -o "$tmp/parser.wasm"
  : >"$tmp/highlights.scm"
  for q in $(jq -r '.highlights[] | "https://raw.githubusercontent.com/\(.repo)/\(.tag)/\(.path)"' <<<"$lang"); do
    curl -fsSL "$q" >>"$tmp/highlights.scm"
    printf '\n' >>"$tmp/highlights.scm"
  done
  wasm=$(sha "$tmp/parser.wasm")
  scm=$(sha "$tmp/highlights.scm")
  mv "$tmp/parser.wasm" "$out/$wasm.wasm"
  mv "$tmp/highlights.scm" "$out/$scm.scm"
  lock=$(jq --arg name "$name" --arg wasm "$wasm" --arg scm "$scm" --argjson ext "$(jq -c .extensions <<<"$lang")" \
    '.[$name] = {extensions: $ext, wasm: $wasm, highlights: $scm}' <<<"$lock")
  echo "$name" >&2
done
jq -S . <<<"$lock" >"$here/../src/grammars.lock.json"
