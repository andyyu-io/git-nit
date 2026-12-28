#!/bin/sh
# Builds dist/NAME.tar.gz from opam packages alone, in the current opam switch.
set -eu

name=$1
profile=$2

opam install . --deps-only --yes
npm --prefix web ci
opam exec -- dune build --root . --ignore-promoted-rules --profile "$profile" @install

rm -rf "dist/$name"
opam exec -- dune install --root . --profile "$profile" --sections bin,man --prefix "dist/$name"
chmod u+w "dist/$name"/bin/*
strip "dist/$name"/bin/*
cp LICENSE "dist/$name/"
tar -C dist -czf "dist/$name.tar.gz" "$name"
