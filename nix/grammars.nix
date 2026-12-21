# The tree-sitter grammars the web UI highlights with, as WebAssembly, with their highlight
# queries. A grammar comes from its repository's release where it publishes a .wasm, and
# is built from nixpkgs otherwise. Queries are the repository's own, at the same version.
#
# The output holds <lang>/<version>/parser-<hash>.wasm and highlights-<hash>.scm (a
# language's queries joined in the order listed; <hash> is the start of the file's SHA-256,
# so a rebuild that changes the bytes gets a new name), and grammars.lock.json, which maps
# each language to those paths and its file extensions. CI uploads the files to R2
# (nix run .#publish-grammars); web/src/grammars.lock.json is a copy of the lock, which
# the grammars-lock check keeps in step.
{ pkgs }:
let
  inherit (pkgs) lib;

  release =
    {
      repo,
      owner ? "tree-sitter",
      version,
      srcHash,
      wasm ? { },
    }:
    {
      inherit version;
      src = pkgs.fetchFromGitHub {
        inherit owner repo;
        rev = version;
        hash = srcHash;
      };
      wasm = lib.mapAttrs (
        asset: hash:
        pkgs.fetchurl {
          url = "https://github.com/${owner}/${repo}/releases/download/${version}/${asset}";
          inherit hash;
        }
      ) wasm;
    };

  wasmTreeSitter = pkgs.pkgsCross.wasm32-wasip1.tree-sitter;
  # The cross package set's build tools come from a separate bootstrap that the binary
  # cache doesn't have, so grammars that run `tree-sitter generate` would build nodejs from
  # source. They only run at build time: use the host's.
  buildGrammar = wasmTreeSitter.buildGrammar.override { inherit (pkgs) nodejs tree-sitter jq; };
  built =
    name:
    let
      parser = buildGrammar wasmTreeSitter.grammars."tree-sitter-${name}";
    in
    {
      inherit (parser) version src;
      wasm = "${parser}/parser.wasm";
    };

  r = {
    bash = release {
      repo = "tree-sitter-bash";
      version = "v0.25.1";
      srcHash = "sha256-ONQ1Ljk3aRWjElSWD2crCFZraZoRj3b3/VELz1789GE=";
      wasm = {
        "tree-sitter-bash.wasm" = "sha256-gpKRnIig99P7MdDNAlPKWpUxvB7egrBTfyxj3Yq+ano=";
      };
    };
    c = release {
      repo = "tree-sitter-c";
      version = "v0.24.2";
      srcHash = "sha256-Juuf57GQI7OAP6O03KtSzyKJAoXtGKjyYJ+sTM1A4mU=";
      wasm = {
        "tree-sitter-c.wasm" = "sha256-g+jXkCudf4x8XNS9mstcfrX69CwJ+FVGsYOWTTtfSPk=";
      };
    };
    css = release {
      repo = "tree-sitter-css";
      version = "v0.25.0";
      srcHash = "sha256-jFsnEyS+FThk7L48FzAdSp5fNPSLvM8hTL/VC5FMlOE=";
      wasm = {
        "tree-sitter-css.wasm" = "sha256-iiOXf+JxNXzObyVO+Iyb6/OFRgLYBGYFrvakXAITXFk=";
      };
    };
    go = release {
      repo = "tree-sitter-go";
      version = "v0.25.0";
      srcHash = "sha256-y7bTET8ypPczPnMVlCaiZuswcA7vFrDOc2jlbfVk5Sk=";
      wasm = {
        "tree-sitter-go.wasm" = "sha256-lQRXPzUrIL5/LxkRdU1xBiKu3BWv/xbV7Y+1ZFaBruc=";
      };
    };
    haskell = release {
      repo = "tree-sitter-haskell";
      version = "v0.24.1";
      srcHash = "sha256-R4KAAaBoDUGuQtR2U+0xdB9iLclWBrm+/blqsCX5ZjQ=";
      wasm = {
        "tree-sitter-haskell.wasm" = "sha256-6onLEZmxyiEC4nOycjnnlbr/FySBKKm808OCWsF9jMA=";
      };
    };
    html = release {
      repo = "tree-sitter-html";
      version = "v0.23.2";
      srcHash = "sha256-Pd5Me1twLGOrRB3pSMVX9M8VKenTK0896aoLznjNkGo=";
      wasm = {
        "tree-sitter-html.wasm" = "sha256-xI/Ngsfqi/lDGACIun8oxIsrtSh4dBeRaL+dMeOUz4U=";
      };
    };
    javascript = release {
      repo = "tree-sitter-javascript";
      version = "v0.25.0";
      srcHash = "sha256-2Jj/SUG+k8lHlGSuPZvHjJojvQFgDiZHZzH8xLu7suE=";
      wasm = {
        "tree-sitter-javascript.wasm" = "sha256-X7SI0Mq7R3WllLq4VoLeWtbOg8DWrJl6n4LdCE1XEkA=";
      };
    };
    javascript_0_23 = release {
      repo = "tree-sitter-javascript";
      version = "v0.23.1";
      srcHash = "sha256-apgWWYD0XOvH5c3BY7kAF7UYtwPJaEvJzC5aWvJ9YQ8=";
    };
    json = release {
      repo = "tree-sitter-json";
      version = "v0.24.8";
      srcHash = "sha256-DNZC2cTy1C8OaMOpEHM6NoRtOIbLaBf0CLXXWCKODlw=";
      wasm = {
        "tree-sitter-json.wasm" = "sha256-0hGfuY1ZEnGbE/lFhXT4YI0tKd++Rfa+H4YOof4qJAU=";
      };
    };
    markdown = release {
      repo = "tree-sitter-markdown";
      owner = "tree-sitter-grammars";
      version = "v0.5.4";
      srcHash = "sha256-8T5EiN8t6nMaKndAxff1hl2DIAhTQY/58oavD9ZrJ5c=";
      wasm = {
        "tree-sitter-markdown.wasm" = "sha256-FhgNu2b0DctUD8dgdfNfUotmhrfI2wqqyztV0aEJjyY=";
      };
    };
    ocaml = release {
      repo = "tree-sitter-ocaml";
      version = "v0.26.0";
      srcHash = "sha256-l2MTyECFscDh79fcCrz7WrJFok9WrXI2LgL+1Sc/pwk=";
      wasm = {
        "tree-sitter-ocaml.wasm" = "sha256-v6Pu+SudPMEReqSG1G7LBsmKOijBdHZgqqWFHfXkUww=";
        "tree-sitter-ocaml_interface.wasm" = "sha256-POA4UMNmGONTApI3Kq6RVqRbWpIyEKh8KFU51/E7A1Q=";
      };
    };
    python = release {
      repo = "tree-sitter-python";
      version = "v0.25.0";
      srcHash = "sha256-F5XH21PjPpbwYylgKdwD3MZ5o0amDt4xf/e5UikPcxY=";
      wasm = {
        "tree-sitter-python.wasm" = "sha256-FhCLUN9O6aMBaHlCUqtV58k7/Fdl1/oKo+M1dSxRX0c=";
      };
    };
    rust = release {
      repo = "tree-sitter-rust";
      version = "v0.24.2";
      srcHash = "sha256-Ls6tB6IxXDQDWwx0BJ7RgbheelC4MH8z97E7wwhkDcY=";
      wasm = {
        "tree-sitter-rust.wasm" = "sha256-JMib2SUiVeSuu8vX0tMIvZLIbdlaEw/cgO+klXe41zg=";
      };
    };
    toml = release {
      repo = "tree-sitter-toml";
      owner = "tree-sitter-grammars";
      version = "v0.7.0";
      srcHash = "sha256-m9RlGkHiOL/PNENrdEPqtPlahSqGymsx7gZrCoN/Lsk=";
      wasm = {
        "tree-sitter-toml.wasm" = "sha256-GsaoOCbDWmiFf4Ml4Ax49ry+9Otts5MabPMEH3bl4J8=";
      };
    };
    typescript = release {
      repo = "tree-sitter-typescript";
      version = "v0.23.2";
      srcHash = "sha256-CU55+YoFJb6zWbJnbd38B7iEGkhukSVpBN7sli6GkGY=";
      wasm = {
        "tree-sitter-typescript.wasm" = "sha256-d4Al21qL4OcPjMw2ceSG3+3dBIwl2einDCbeLhv2+X0=";
        "tree-sitter-tsx.wasm" = "sha256-eeXadepihVoM1nF3aF8BZOrIfV9jCzy+HgoJl1GtMPg=";
      };
    };
    yaml = release {
      repo = "tree-sitter-yaml";
      owner = "tree-sitter-grammars";
      version = "v0.7.2";
      srcHash = "sha256-BX6TOfAZLW+0h2TNsgsLC9K2lfirraCWlBN2vCKiXQ4=";
      wasm = {
        "tree-sitter-yaml.wasm" = "sha256-Cg5evP6wsr8nLQcTlu7tEHssSyYXtp1ZWbE/eLNXpNY=";
      };
    };
  };

  nix = built "nix";

  # The release's own grammar, its queries at queries/<file>.
  fromRelease = rel: asset: {
    inherit (rel) version;
    wasm = rel.wasm.${asset};
  };
  query = rel: file: "${rel.src}/queries/${file}";

  # TypeScript's queries extend the JavaScript ones of the version it was released with.
  typescriptHighlights = [
    (query r.typescript "highlights.scm")
    (query r.javascript_0_23 "highlights.scm")
  ];

  languages = [
    {
      name = "bash";
      extensions = [
        "sh"
        "bash"
      ];
      grammar = fromRelease r.bash "tree-sitter-bash.wasm";
      highlights = [ (query r.bash "highlights.scm") ];
    }
    {
      name = "c";
      extensions = [
        "c"
        "h"
      ];
      grammar = fromRelease r.c "tree-sitter-c.wasm";
      highlights = [ (query r.c "highlights.scm") ];
    }
    {
      name = "css";
      extensions = [ "css" ];
      grammar = fromRelease r.css "tree-sitter-css.wasm";
      highlights = [ (query r.css "highlights.scm") ];
    }
    {
      name = "go";
      extensions = [ "go" ];
      grammar = fromRelease r.go "tree-sitter-go.wasm";
      highlights = [ (query r.go "highlights.scm") ];
    }
    {
      name = "haskell";
      extensions = [ "hs" ];
      grammar = fromRelease r.haskell "tree-sitter-haskell.wasm";
      highlights = [ (query r.haskell "highlights.scm") ];
    }
    {
      name = "html";
      extensions = [
        "html"
        "htm"
      ];
      grammar = fromRelease r.html "tree-sitter-html.wasm";
      highlights = [ (query r.html "highlights.scm") ];
    }
    {
      name = "javascript";
      extensions = [
        "js"
        "mjs"
        "cjs"
        "jsx"
      ];
      grammar = fromRelease r.javascript "tree-sitter-javascript.wasm";
      highlights = map (query r.javascript) [
        "highlights.scm"
        "highlights-jsx.scm"
        "highlights-params.scm"
      ];
    }
    {
      name = "json";
      extensions = [ "json" ];
      grammar = fromRelease r.json "tree-sitter-json.wasm";
      highlights = [ (query r.json "highlights.scm") ];
    }
    {
      name = "markdown";
      extensions = [
        "md"
        "markdown"
      ];
      grammar = fromRelease r.markdown "tree-sitter-markdown.wasm";
      highlights = [ "${r.markdown.src}/tree-sitter-markdown/queries/highlights.scm" ];
    }
    {
      name = "nix";
      extensions = [ "nix" ];
      grammar = nix;
      highlights = [ "${nix.src}/queries/highlights.scm" ];
    }
    {
      name = "ocaml";
      extensions = [ "ml" ];
      grammar = fromRelease r.ocaml "tree-sitter-ocaml.wasm";
      highlights = [ (query r.ocaml "highlights.scm") ];
    }
    {
      name = "ocaml-interface";
      extensions = [ "mli" ];
      grammar = fromRelease r.ocaml "tree-sitter-ocaml_interface.wasm";
      highlights = [ (query r.ocaml "highlights.scm") ];
    }
    {
      name = "python";
      extensions = [
        "py"
        "pyi"
      ];
      grammar = fromRelease r.python "tree-sitter-python.wasm";
      highlights = [ (query r.python "highlights.scm") ];
    }
    {
      name = "rust";
      extensions = [ "rs" ];
      grammar = fromRelease r.rust "tree-sitter-rust.wasm";
      highlights = [ (query r.rust "highlights.scm") ];
    }
    {
      name = "toml";
      extensions = [ "toml" ];
      grammar = fromRelease r.toml "tree-sitter-toml.wasm";
      highlights = [ (query r.toml "highlights.scm") ];
    }
    {
      name = "tsx";
      extensions = [ "tsx" ];
      grammar = fromRelease r.typescript "tree-sitter-tsx.wasm";
      highlights = [
        (query r.typescript "highlights.scm")
        (query r.javascript_0_23 "highlights-jsx.scm")
        (query r.javascript_0_23 "highlights.scm")
      ];
    }
    {
      name = "typescript";
      extensions = [
        "ts"
        "mts"
        "cts"
      ];
      grammar = fromRelease r.typescript "tree-sitter-typescript.wasm";
      highlights = typescriptHighlights;
    }
    {
      name = "yaml";
      extensions = [
        "yml"
        "yaml"
      ];
      grammar = fromRelease r.yaml "tree-sitter-yaml.wasm";
      highlights = [ (query r.yaml "highlights.scm") ];
    }
  ];

  install =
    l:
    let
      dir = "${l.name}/${l.grammar.version}";
    in
    ''
      mkdir -p "$out/${dir}"
      cat ${lib.escapeShellArgs l.highlights} > highlights.scm
      wasm="${dir}/parser-$(sha256sum ${l.grammar.wasm} | cut -c1-16).wasm"
      scm="${dir}/highlights-$(sha256sum highlights.scm | cut -c1-16).scm"
      cp ${l.grammar.wasm} "$out/$wasm"
      mv highlights.scm "$out/$scm"
      jq --arg name ${l.name} --arg wasm "$wasm" --arg scm "$scm" \
        --argjson ext ${lib.escapeShellArg (builtins.toJSON l.extensions)} \
        '.[$name] = {extensions: $ext, wasm: $wasm, highlights: $scm}' lock.json > next.json
      mv next.json lock.json
    '';
in
pkgs.runCommand "git-nit-grammars" { nativeBuildInputs = [ pkgs.jq ]; } ''
  echo '{}' > lock.json
  ${lib.concatMapStrings install languages}
  jq -S . lock.json > "$out/grammars.lock.json"
''
