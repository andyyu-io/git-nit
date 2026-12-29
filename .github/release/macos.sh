#!/bin/sh
# Builds a macOS binary that needs only the system's libraries. It keeps what it downloads
# and installs in the directory $1, and needs opam, node, pkg-config and gmp.
set -eu

work=$1
name=$2
mkdir -p "$work/lib" "$work/pkgconfig"
work=$(cd "$work" && pwd)

export MACOSX_DEPLOYMENT_TARGET=15.0
export PKG_CONFIG_PATH="$work/pkgconfig"

# OCaml compresses .cmt files with zstd, which cmt2scip reads and macOS doesn't have.
zstd=zstd-1.5.7
curl -fsSL -o "$work/$zstd.tar.gz" "https://github.com/facebook/zstd/releases/download/v1.5.7/$zstd.tar.gz"
echo "eb33e51f49a15e023950cd7825ca74a4a2b43db8354825ac24fc1b7ee09e6fa3  $work/$zstd.tar.gz" | shasum -a 256 -c -
tar -C "$work" -xzf "$work/$zstd.tar.gz"
make -C "$work/$zstd/lib" libzstd.a
cp "$work/$zstd/lib/libzstd.a" "$work/lib/"
cat >"$work/pkgconfig/libzstd.pc" <<EOF
Name: zstd
Description: zstd, static
Version: 1.5.7
Libs: -L$work/lib -lzstd
Cflags: -I$work/$zstd/lib
EOF
cat >"$work/pkgconfig/sqlite3.pc" <<EOF
Name: sqlite3
Description: the system's sqlite
Version: 3
Libs: -lsqlite3
Cflags:
EOF

export OPAMROOT="$work/opam" OPAMYES=1 OPAMASSUMEDEPEXTS=1
opam init --bare --no-setup --disable-sandboxing
opam switch create release ocaml-base-compiler.5.5.2
export OPAMSWITCH=release
sh .github/release/package.sh "$name" release

for bin in "dist/$name"/bin/*; do
  otool -L "$bin"
  if otool -L "$bin" | tail -n +2 | grep -vE '^[[:space:]]+(/usr/lib|/System)/'; then
    echo "$bin needs a library that isn't the system's" >&2
    exit 1
  fi
done
