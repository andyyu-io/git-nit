#!/bin/sh
# Builds static Linux binaries. Run it as root in an Alpine container, at the repository's root.
set -eu

apk add --no-cache bash build-base curl git gmp-dev linux-headers nodejs npm opam \
  patch pkgconf rsync sqlite-dev sqlite-static tar zlib-static zstd-dev zstd-static

export OPAMROOT=/opam OPAMYES=1
opam init --bare --no-setup --disable-sandboxing
opam switch create release ocaml-base-compiler.5.5.2
export OPAMSWITCH=release
sh .github/release/package.sh "$1" static
