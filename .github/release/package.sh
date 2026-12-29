#!/bin/sh
# Builds dist/NAME.tar.gz from opam packages alone, in the current opam switch.
set -eu

name=$1

opam install . --deps-only --yes
npm --prefix web ci
opam exec -- dune build --release

rm -rf "dist/$name"
opam exec -- dune install --release --sections bin,man \
  --prefix "dist/$name" --mandir "$PWD/dist/$name/share/man"
chmod u+w "dist/$name"/bin/*
strip "dist/$name"/bin/*
mkdir -p "dist/$name/share/doc/git-nit"
cp LICENSE "dist/$name/share/doc/git-nit/"
tar -C dist -czf "dist/$name.tar.gz" "$name"
