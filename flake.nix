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
        atdts = ocamlPackages.buildDunePackage {
          pname = "atdts";
          inherit (ocamlPackages.atd) version src;
          buildInputs = [
            ocamlPackages.atd
            ocamlPackages.cmdliner
            ocamlPackages.re
          ];
        };
        grammars = import ./nix/grammars.nix { inherit pkgs; };
        # dune runs Vite itself, as in development, on node_modules that npmConfigHook installs
        # in web/ from the lock, so the lock is the only hash to keep.
        git-nit = ocamlPackages.buildDunePackage {
          pname = "git_nit";
          version = "0-unstable";
          src = pkgs.lib.fileset.toSource {
            root = ./.;
            fileset = pkgs.lib.fileset.unions [
              ./dune-project
              ./bin
              ./lib
              ./test
              ./web
            ];
          };
          npmDeps = pkgs.importNpmLock { npmRoot = ./web; };
          npmRoot = "web";
          # The source has no .git, so bin/built_from.sh reads the commit from here.
          GIT_NIT_REV = self.rev or self.dirtyRev or "";
          nativeBuildInputs = [
            pkgs.nodejs
            pkgs.importNpmLock.npmConfigHook
            atdts
            ocamlPackages.atdgen
            ocamlPackages.crunch
            ocamlPackages.cmdliner
          ];
          buildInputs = [
            ocamlPackages.eio_main
            ocamlPackages.cohttp-eio
            ocamlPackages.caqti
            ocamlPackages.caqti-eio
            ocamlPackages.caqti-driver-sqlite3
            ocamlPackages.yojson
            ocamlPackages.lsp
            ocamlPackages.ptime
            ocamlPackages.atdgen-runtime
            ocamlPackages.cmdliner
          ];
          meta.mainProgram = "git-nit";
        };
        lsp2scip = pkgs.rustPlatform.buildRustPackage {
          pname = "lsp2scip";
          version = "0-unstable";
          src = pkgs.lib.fileset.toSource {
            root = ./lsp2scip;
            fileset = pkgs.lib.fileset.unions [
              ./lsp2scip/Cargo.toml
              ./lsp2scip/Cargo.lock
              ./lsp2scip/src
              ./lsp2scip/tests
            ];
          };
          cargoLock.lockFile = ./lsp2scip/Cargo.lock;
          nativeCheckInputs = [
            pkgs.git
            ocamlPackages.ocaml
            ocamlPackages.dune_3
            ocamlPackages.findlib
            ocamlPackages.ocaml-lsp
          ];
          meta.mainProgram = "lsp2scip";
        };
        # Uploads the grammars to R2 under grammars/, skipping files it already holds (a file's
        # name changes with its content). CI runs it with the bucket's S3 credentials in
        # AWS_ACCESS_KEY_ID and AWS_SECRET_ACCESS_KEY, and R2_ENDPOINT and R2_BUCKET.
        publishGrammars = pkgs.writeShellApplication {
          name = "publish-grammars";
          runtimeInputs = [ pkgs.awscli2 ];
          text = ''
            : "''${R2_ENDPOINT:?}" "''${R2_BUCKET:?}"
            s3() { aws --region auto --endpoint-url "$R2_ENDPOINT" s3api "$@"; }
            cd ${grammars}
            find . -type f \( -name '*.wasm' -o -name '*.scm' \) | sort | while read -r f; do
              key="grammars/''${f#./}"
              if s3 head-object --bucket "$R2_BUCKET" --key "$key" >/dev/null 2>&1; then continue; fi
              case "$f" in
                *.wasm) type=application/wasm ;;
                *) type="text/plain; charset=utf-8" ;;
              esac
              s3 put-object --bucket "$R2_BUCKET" --key "$key" --body "$f" --content-type "$type" \
                --cache-control "public, max-age=31536000, immutable" >/dev/null
              echo "uploaded $key" >&2
            done
          '';
        };
      in
      {
        packages.grammars = grammars;
        packages.git-nit = git-nit;
        packages.default = git-nit;
        packages.lsp2scip = lsp2scip;
        checks.git-nit = git-nit;
        checks.lsp2scip = lsp2scip;

        apps.publish-grammars = {
          type = "app";
          program = "${publishGrammars}/bin/publish-grammars";
        };

        # web/src/grammars.lock.json is the built lock: cp result/grammars.lock.json web/src/
        # after nix build .#grammars.
        checks.grammars-lock = pkgs.runCommand "grammars-lock" { } ''
          diff ${./web/src/grammars.lock.json} ${grammars}/grammars.lock.json
          touch "$out"
        '';

        devShells.default = pkgs.mkShell {
          name = "git-nit";
          # web/src/highlighter.test.ts highlights with the real grammars.
          GIT_NIT_GRAMMARS = grammars;
          packages = [
            ocamlPackages.ocaml
            ocamlPackages.dune_3
            ocamlPackages.findlib
            ocamlPackages.ocaml-lsp
            ocamlPackages.ocamlformat
            ocamlPackages.utop
            ocamlPackages.eio_main
            ocamlPackages.cohttp-eio
            ocamlPackages.caqti
            ocamlPackages.caqti-eio
            ocamlPackages.caqti-driver-sqlite3
            ocamlPackages.yojson
            ocamlPackages.lsp
            ocamlPackages.ptime
            ocamlPackages.atdgen
            ocamlPackages.atdgen-runtime
            atdts
            ocamlPackages.crunch
            ocamlPackages.cmdliner
            ocamlPackages.alcotest
            pkgs.sqlite
            pkgs.nodejs
            pkgs.hyperfine
            pkgs.cargo
            pkgs.rustc
            pkgs.clippy
            pkgs.rustfmt
          ];
        };
      }
    );
}
