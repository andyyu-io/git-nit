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
