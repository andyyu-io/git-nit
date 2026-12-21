#!/usr/bin/env bash
# Runs the screenshot tests (playwright.config.ts): builds git-nit and the grammars, starts
# Playwright's browser server in its Linux image, and runs the tests here against it.
# Arguments go to playwright test, such as --update-snapshots or a test's name.
set -euo pipefail
cd "$(dirname "$0")/../.."
dune build --root .
GIT_NIT_GRAMMARS=$(nix build --no-link --print-out-paths .#grammars)
export GIT_NIT_GRAMMARS
cd web
version=$(node -p 'require("./package.json").devDependencies["@playwright/test"]')
# --ipc=host is what https://playwright.dev/docs/docker recommends for Chromium
container=$(docker run -d --rm --init --ipc=host -p 127.0.0.1::3000 -v "$PWD/node_modules:/node_modules:ro" \
  "mcr.microsoft.com/playwright:v$version-noble" \
  node /node_modules/@playwright/test/cli.js run-server --port 3000 --host 0.0.0.0)
trap 'docker stop "$container" >/dev/null' EXIT
port=$(docker port "$container" 3000/tcp | head -1 | sed 's/.*://')
for _ in $(seq 60); do
  if curl -s -o /dev/null "http://127.0.0.1:$port/"; then break; fi
  sleep 0.5
done
export GIT_NIT_PLAYWRIGHT_WS="ws://127.0.0.1:$port/"
node_modules/.bin/playwright test "$@"
