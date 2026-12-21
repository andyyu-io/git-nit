# The tree-sitter grammars the web UI highlights with, as WebAssembly, with their highlight
# queries. A grammar comes from its repository's release where it publishes a .wasm, and
# is built from nixpkgs otherwise. Queries are the repository's own, at the same version.
#
# A language is chosen for a file (web/src/filetype.ts) by its name (names: regular
# expressions in JavaScript's syntax, matched against the whole file name without its
# directory), then its extension (extensions), then for a file without one, the
# interpreter its #! line runs (interpreters, without a trailing version: python3 is
# python). The build fails on a name that isn't a valid regular expression.
#
# The output holds <lang>/<version>/parser-<hash>.wasm and highlights-<hash>.scm (a
# language's queries joined in the order listed; <hash> is the start of the file's SHA-256,
# so a rebuild that changes the bytes gets a new name), and grammars.lock.json, which maps
# each language to those paths and the rules above. The UI resolves names with two more
# queries, where a language's repository has them: locals (its scopes, and the
# definitions and references in them) and tags (its functions, classes and the like, and
# the references to them by name), as locals-<hash>.scm and tags-<hash>.scm. CI uploads the files to R2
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
  parser = name: buildGrammar wasmTreeSitter.grammars."tree-sitter-${name}";
  built = name: {
    inherit (parser name) version;
    wasm = "${parser name}/parser.wasm";
  };
  builtHighlights = name: [ "${(parser name).src}/queries/highlights.scm" ];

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
    diff = release {
      repo = "tree-sitter-diff";
      owner = "the-mikedavis";
      version = "v0.2.0";
      srcHash = "sha256-5HCBFE/99DJ9AYWSk18WRF3RGQpgpYAYA37bT54F0DI=";
      wasm = {
        "tree-sitter-diff.wasm" = "sha256-gSNaKF8pZNM3Z8x26VEcZpQFC3Ogma/kw+QB5fh/lYc=";
      };
    };
    elixir = release {
      repo = "tree-sitter-elixir";
      owner = "elixir-lang";
      version = "v0.3.5";
      srcHash = "sha256-C5/+t49pcFh45GqLZRjRs/sH8Ej+dklR/brad+snsyQ=";
      wasm = {
        "tree-sitter-elixir.wasm" = "sha256-GBiuDXND+ICrsLeTLJqBXwmJbKZ7PhJglqLddnfRR3s=";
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
    java = release {
      repo = "tree-sitter-java";
      version = "v0.23.5";
      srcHash = "sha256-OvEO1BLZLjP3jt4gar18kiXderksFKO0WFXDQqGLRIY=";
      wasm = {
        "tree-sitter-java.wasm" = "sha256-T96sTKbKCJ8GxvflYqvKwXM81GVyjMcDHrtzwgGRIsQ=";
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
    kotlin = release {
      repo = "tree-sitter-kotlin";
      owner = "fwcd";
      version = "0.3.8";
      srcHash = "sha256-kze1kF8naH2qQou58MKMhzmMXk0ouzcP6i3F61kOYi8=";
      wasm = {
        "tree-sitter-kotlin.wasm" = "sha256-xiTnRDs3HCitxdgWdOcwZ1ZMElVevj7ZamyNuBS3YC0=";
      };
    };
    lua = release {
      repo = "tree-sitter-lua";
      owner = "tree-sitter-grammars";
      version = "v0.5.0";
      srcHash = "sha256-VzaaN5pj7jMAb/u1fyyH6XmLI+yJpsTlkwpLReTlFNY=";
      wasm = {
        "tree-sitter-lua.wasm" = "sha256-3wihcE5QTHC426Sj5vjgyZpPuU4bFpPSlp9TFB0J8NQ=";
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
    php = release {
      repo = "tree-sitter-php";
      version = "v0.25.2";
      srcHash = "sha256-gHEWu+kN6gGJSl15R04NBo4XFaBplIPytmL06YyPRh0=";
      wasm = {
        "tree-sitter-php.wasm" = "sha256-SBJ5OQ6GQ6UHLYZmLDk5YRAu6X9p/q7fNAgqOojyI+w=";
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
    ruby = release {
      repo = "tree-sitter-ruby";
      version = "v0.23.1";
      srcHash = "sha256-iu3MVJl0Qr/Ba+aOttmEzMiVY6EouGi5wGOx5ofROzA=";
      wasm = {
        "tree-sitter-ruby.wasm" = "sha256-CalkJ9fHLwYT7UcM2YEiI/xKkdapwCXAI1zGvVn/lvQ=";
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
    scala = release {
      repo = "tree-sitter-scala";
      version = "v0.26.15";
      srcHash = "sha256-7LrhFuJ7w9LeP59S2w2/Ky6oTEqfo9UWBqNOJySWgzg=";
      wasm = {
        "tree-sitter-scala.wasm" = "sha256-JcTCflv2DM+uC03HqYaz8Y3lnr+4CSWVg/n7fKNIZp0=";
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
    zig = release {
      repo = "tree-sitter-zig";
      owner = "tree-sitter-grammars";
      version = "v1.1.2";
      srcHash = "sha256-lDMmnmeGr2ti9W692ZqySWObzSUa9vY7f+oHZiE8N+U=";
      wasm = {
        "tree-sitter-zig.wasm" = "sha256-VLO4PdnGLaWBXwYTK8P8kU2dzHgDcLMkFkRqC3lp6MY=";
      };
    };
  };

  # The release's own grammar.
  fromRelease = rel: asset: {
    inherit (rel) version;
    wasm = rel.wasm.${asset};
  };
  query = rel: file: "${rel.src}/queries/${file}";

  # TypeScript's queries extend the JavaScript ones of the version it was released with
  # (r.javascript_0_23).
  languages = [
    {
      name = "bash";
      grammar = fromRelease r.bash "tree-sitter-bash.wasm";
      highlights = [ (query r.bash "highlights.scm") ];
      extensions = [
        "sh"
        "bash"
      ];
      names = [
        "\\.(bashrc|bash_profile|bash_logout|profile)"
        "PKGBUILD"
      ];
      interpreters = [
        "sh"
        "bash"
        "dash"
        "ksh"
        "zsh"
      ];
    }
    {
      name = "c";
      grammar = fromRelease r.c "tree-sitter-c.wasm";
      highlights = [ (query r.c "highlights.scm") ];
      tags = [ (query r.c "tags.scm") ];
      extensions = [
        "c"
        "h"
      ];
    }
    {
      name = "cmake";
      grammar = built "cmake";
      highlights = builtHighlights "cmake";
      extensions = [ "cmake" ];
      names = [ "CMakeLists\\.txt" ];
    }
    {
      name = "css";
      grammar = fromRelease r.css "tree-sitter-css.wasm";
      highlights = [ (query r.css "highlights.scm") ];
      extensions = [ "css" ];
    }
    {
      name = "diff";
      grammar = fromRelease r.diff "tree-sitter-diff.wasm";
      highlights = [ (query r.diff "highlights.scm") ];
      extensions = [
        "diff"
        "patch"
      ];
    }
    {
      name = "dockerfile";
      grammar = built "dockerfile";
      highlights = builtHighlights "dockerfile";
      extensions = [ "dockerfile" ];
      names = [
        "(Docker|Container)file(\\..+)?"
        "[^.]+\\.(Docker|Container)file"
      ];
    }
    {
      name = "elixir";
      grammar = fromRelease r.elixir "tree-sitter-elixir.wasm";
      highlights = [ (query r.elixir "highlights.scm") ];
      tags = [ (query r.elixir "tags.scm") ];
      extensions = [
        "ex"
        "exs"
      ];
      names = [ "mix\\.lock" ];
      interpreters = [ "elixir" ];
    }
    {
      name = "go";
      grammar = fromRelease r.go "tree-sitter-go.wasm";
      highlights = [ (query r.go "highlights.scm") ];
      tags = [ (query r.go "tags.scm") ];
      extensions = [ "go" ];
    }
    {
      name = "haskell";
      grammar = fromRelease r.haskell "tree-sitter-haskell.wasm";
      highlights = [ (query r.haskell "highlights.scm") ];
      extensions = [ "hs" ];
      interpreters = [
        "runghc"
        "runhaskell"
      ];
    }
    {
      name = "html";
      grammar = fromRelease r.html "tree-sitter-html.wasm";
      highlights = [ (query r.html "highlights.scm") ];
      extensions = [
        "html"
        "htm"
      ];
    }
    {
      name = "ini";
      grammar = built "ini";
      highlights = builtHighlights "ini";
      extensions = [
        "ini"
        "cfg"
      ];
      names = [ "\\.(gitconfig|editorconfig|gitmodules)" ];
    }
    {
      name = "java";
      grammar = fromRelease r.java "tree-sitter-java.wasm";
      highlights = [ (query r.java "highlights.scm") ];
      tags = [ (query r.java "tags.scm") ];
      extensions = [ "java" ];
    }
    {
      name = "javascript";
      grammar = fromRelease r.javascript "tree-sitter-javascript.wasm";
      highlights = map (query r.javascript) [
        "highlights.scm"
        "highlights-jsx.scm"
        "highlights-params.scm"
      ];
      locals = [ (query r.javascript "locals.scm") ];
      tags = [ (query r.javascript "tags.scm") ];
      extensions = [
        "js"
        "mjs"
        "cjs"
        "jsx"
      ];
      interpreters = [
        "node"
        "nodejs"
        "bun"
      ];
    }
    {
      name = "json";
      grammar = fromRelease r.json "tree-sitter-json.wasm";
      highlights = [ (query r.json "highlights.scm") ];
      extensions = [ "json" ];
      names = [ "flake\\.lock" ];
    }
    {
      name = "kotlin";
      grammar = fromRelease r.kotlin "tree-sitter-kotlin.wasm";
      highlights = [ (query r.kotlin "highlights.scm") ];
      extensions = [
        "kt"
        "kts"
      ];
    }
    {
      name = "lua";
      grammar = fromRelease r.lua "tree-sitter-lua.wasm";
      highlights = [ (query r.lua "highlights.scm") ];
      locals = [ (query r.lua "locals.scm") ];
      tags = [ (query r.lua "tags.scm") ];
      extensions = [ "lua" ];
      interpreters = [
        "lua"
        "luajit"
      ];
    }
    {
      name = "make";
      grammar = built "make";
      highlights = builtHighlights "make";
      extensions = [ "mk" ];
      names = [ "(GNU)?[Mm]akefile(\\..+)?" ];
      interpreters = [ "make" ];
    }
    {
      name = "markdown";
      grammar = fromRelease r.markdown "tree-sitter-markdown.wasm";
      highlights = [ "${r.markdown.src}/tree-sitter-markdown/queries/highlights.scm" ];
      extensions = [
        "md"
        "markdown"
      ];
    }
    {
      name = "nix";
      grammar = built "nix";
      highlights = builtHighlights "nix";
      extensions = [ "nix" ];
    }
    {
      name = "ocaml";
      grammar = fromRelease r.ocaml "tree-sitter-ocaml.wasm";
      highlights = [ (query r.ocaml "highlights.scm") ];
      locals = [ (query r.ocaml "locals.scm") ];
      tags = [ (query r.ocaml "tags.scm") ];
      extensions = [ "ml" ];
      interpreters = [ "ocaml" ];
    }
    {
      name = "ocaml-interface";
      grammar = fromRelease r.ocaml "tree-sitter-ocaml_interface.wasm";
      highlights = [ (query r.ocaml "highlights.scm") ];
      extensions = [ "mli" ];
    }
    {
      name = "php";
      grammar = fromRelease r.php "tree-sitter-php.wasm";
      highlights = [ (query r.php "highlights.scm") ];
      tags = [ (query r.php "tags.scm") ];
      extensions = [ "php" ];
      interpreters = [ "php" ];
    }
    {
      name = "proto";
      grammar = built "proto";
      highlights = builtHighlights "proto";
      extensions = [ "proto" ];
    }
    {
      name = "python";
      grammar = fromRelease r.python "tree-sitter-python.wasm";
      highlights = [ (query r.python "highlights.scm") ];
      tags = [ (query r.python "tags.scm") ];
      extensions = [
        "py"
        "pyi"
      ];
      interpreters = [ "python" ];
    }
    {
      name = "ruby";
      grammar = fromRelease r.ruby "tree-sitter-ruby.wasm";
      highlights = [ (query r.ruby "highlights.scm") ];
      locals = [ (query r.ruby "locals.scm") ];
      tags = [ (query r.ruby "tags.scm") ];
      extensions = [ "rb" ];
      names = [ "(Gem|Rake)file" ];
      interpreters = [ "ruby" ];
    }
    {
      name = "rust";
      grammar = fromRelease r.rust "tree-sitter-rust.wasm";
      highlights = [ (query r.rust "highlights.scm") ];
      tags = [ (query r.rust "tags.scm") ];
      extensions = [ "rs" ];
    }
    {
      name = "scala";
      grammar = fromRelease r.scala "tree-sitter-scala.wasm";
      highlights = [ (query r.scala "highlights.scm") ];
      locals = [ (query r.scala "locals.scm") ];
      tags = [ (query r.scala "tags.scm") ];
      extensions = [
        "scala"
        "sc"
        "sbt"
      ];
      interpreters = [ "scala" ];
    }
    {
      name = "sql";
      grammar = built "sql";
      highlights = builtHighlights "sql";
      extensions = [ "sql" ];
    }
    {
      name = "toml";
      grammar = fromRelease r.toml "tree-sitter-toml.wasm";
      highlights = [ (query r.toml "highlights.scm") ];
      extensions = [ "toml" ];
      names = [ "(Cargo|uv)\\.lock" ];
    }
    {
      name = "tsx";
      grammar = fromRelease r.typescript "tree-sitter-tsx.wasm";
      highlights = [
        (query r.typescript "highlights.scm")
        (query r.javascript_0_23 "highlights-jsx.scm")
        (query r.javascript_0_23 "highlights.scm")
      ];
      locals = [
        (query r.typescript "locals.scm")
        (query r.javascript_0_23 "locals.scm")
      ];
      tags = [
        (query r.typescript "tags.scm")
        (query r.javascript_0_23 "tags.scm")
      ];
      extensions = [ "tsx" ];
    }
    {
      name = "typescript";
      grammar = fromRelease r.typescript "tree-sitter-typescript.wasm";
      highlights = [
        (query r.typescript "highlights.scm")
        (query r.javascript_0_23 "highlights.scm")
      ];
      locals = [
        (query r.typescript "locals.scm")
        (query r.javascript_0_23 "locals.scm")
      ];
      tags = [
        (query r.typescript "tags.scm")
        (query r.javascript_0_23 "tags.scm")
      ];
      extensions = [
        "ts"
        "mts"
        "cts"
      ];
      interpreters = [
        "deno"
        "ts-node"
      ];
    }
    {
      name = "yaml";
      grammar = fromRelease r.yaml "tree-sitter-yaml.wasm";
      highlights = [ (query r.yaml "highlights.scm") ];
      extensions = [
        "yml"
        "yaml"
      ];
    }
    {
      name = "zig";
      grammar = fromRelease r.zig "tree-sitter-zig.wasm";
      highlights = [ (query r.zig "highlights.scm") ];
      extensions = [
        "zig"
        "zon"
      ];
    }
  ];

  install =
    l:
    let
      dir = "${l.name}/${l.grammar.version}";
      rules = builtins.toJSON {
        inherit (l) extensions;
        names = l.names or [ ];
        interpreters = l.interpreters or [ ];
      };
      # A query only some languages have: its file, and its path added to the lock's entry.
      optional =
        kind:
        lib.optionalString ((l.${kind} or [ ]) != [ ]) ''
          cat ${lib.escapeShellArgs l.${kind}} > ${kind}.scm
          path="${dir}/${kind}-$(sha256sum ${kind}.scm | cut -c1-16).scm"
          mv ${kind}.scm "$out/$path"
          extra=$(jq --arg path "$path" '. + {${kind}: $path}' <<< "$extra")
        '';
    in
    ''
      mkdir -p "$out/${dir}"
      cat ${lib.escapeShellArgs l.highlights} > highlights.scm
      wasm="${dir}/parser-$(sha256sum ${l.grammar.wasm} | cut -c1-16).wasm"
      scm="${dir}/highlights-$(sha256sum highlights.scm | cut -c1-16).scm"
      cp ${l.grammar.wasm} "$out/$wasm"
      mv highlights.scm "$out/$scm"
      extra='{}'
      ${optional "locals"}
      ${optional "tags"}
      jq --arg name ${l.name} --arg wasm "$wasm" --arg scm "$scm" \
        --argjson rules ${lib.escapeShellArg rules} --argjson extra "$extra" \
        '.[$name] = $rules + {wasm: $wasm, highlights: $scm} + $extra' lock.json > next.json
      mv next.json lock.json
    '';
in
pkgs.runCommand "git-nit-grammars"
  {
    nativeBuildInputs = [
      pkgs.jq
      pkgs.nodejs
    ];
  }
  ''
    echo '{}' > lock.json
    ${lib.concatMapStrings install languages}
    node -e '
      const lock = JSON.parse(require("fs").readFileSync("lock.json", "utf8"));
      for (const [name, l] of Object.entries(lock))
        for (const n of l.names) {
          try { new RegExp(n); } catch (e) { console.error(name + ": " + e.message); process.exitCode = 1; }
        }
    '
    jq -S . lock.json > "$out/grammars.lock.json"
  ''
