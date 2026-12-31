## Install

macOS 15 or later, on Apple silicon:

```
mkdir -p ~/.local
curl -fL https://github.com/andyyu-io/git-nit/releases/download/VERSION/git-nit-macos-arm64.tar.gz | tar xz -C ~/.local --strip-components 1
```

Linux on x86_64 (on arm64, take `git-nit-linux-arm64.tar.gz`):

```
mkdir -p ~/.local
curl -fL https://github.com/andyyu-io/git-nit/releases/download/VERSION/git-nit-linux-x86_64.tar.gz | tar xz -C ~/.local --strip-components 1
```

Have `~/.local/bin` on your `PATH`, then run `git nit version`.

Linux needs glibc 2.35 or later and sqlite (`libsqlite3-0` on Debian and Ubuntu). `cmt2scip`, which indexes OCaml, needs zstd (`brew install zstd`, or `libzstd1`).

### "Apple could not verify git-nit is free of malware"

macOS says this if you download the archive with a browser, as the binaries aren't notarized by Apple. Use `curl` as above, or allow the copy you unpacked:

```
xattr -dr com.apple.quarantine ~/Downloads/git-nit-macos-arm64
```
