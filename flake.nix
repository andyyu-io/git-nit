{
  description = "git-nit - local code review between you and agents";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = nixpkgs.legacyPackages.${system};
        ocamlPackages = pkgs.ocaml-ng.ocamlPackages_5_5 or pkgs.ocamlPackages;
      in
      {
        devShells.default = pkgs.mkShell {
          name = "git-nit";
          packages = [
            ocamlPackages.ocaml
            ocamlPackages.dune_3
            ocamlPackages.findlib
            ocamlPackages.ocaml-lsp
            ocamlPackages.ocamlformat
            ocamlPackages.utop
            ocamlPackages.eio_main
            ocamlPackages.cohttp-eio
            ocamlPackages.sqlite3
            ocamlPackages.caqti
            ocamlPackages.caqti-eio
            ocamlPackages.caqti-driver-sqlite3
            ocamlPackages.yojson
            ocamlPackages.ptime
            ocamlPackages.atdgen
            ocamlPackages.atdgen-runtime
            ocamlPackages.cmdliner
            ocamlPackages.alcotest
            pkgs.sqlite
            pkgs.nodejs
            pkgs.hyperfine
          ];
        };
      }
    );
}
