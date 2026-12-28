# Building git-nit

## With Nix

From a checkout:

```
nix build
./result/bin/git-nit --help
```

`nix profile add .` installs it.

## With dune, in the Nix dev shell

```
nix develop
npm --prefix web ci
dune build
dune install
```

`dune install` puts it in your opam switch. If you don't use opam, add `--prefix ~/.local`.

[AGENTS.md](AGENTS.md) has the rest of the development setup, such as tests and formatting.

## With opam, without Nix

You need opam and Node 22.12 or later. opam asks to install the system packages it needs, such as sqlite's and gmp's headers. From a checkout:

```
opam switch create . ocaml-base-compiler.5.5.2 --deps-only
npm --prefix web ci
opam exec -- dune build --release
opam exec -- dune install --release --prefix ~/.local
```

`--release` uses the generated files as committed. Without it, dune generates `web/src/api.ts` again, which needs the patched `atdts` that only the Nix dev shell has. So use that shell to change `lib/model/api.atd`.

The packages it needs are in `dune-project`. `dune build` writes `git_nit.opam` from it.

## Releases

Pushing a tag publishes one:

```
git tag -a v0.1.0 -m v0.1.0
git push origin v0.1.0
```

[release.yml](.github/workflows/release.yml) then builds the binaries with opam. The Linux ones are static, built in Alpine. To build one yourself, with Docker:

```
docker run --rm -v "$PWD:/src" -w /src -e GIT_NIT_REV=v0.1.0 alpine:3.25 sh .github/release/alpine.sh git-nit-linux-x86_64
```

It writes `dist/git-nit-linux-x86_64.tar.gz`. The name doesn't choose the architecture: that is the one Docker runs.
