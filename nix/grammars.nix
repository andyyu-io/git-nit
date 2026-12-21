# The tree-sitter grammars the web UI highlights with, as WebAssembly, with their highlight
# queries. A grammar comes from its repository's release where it publishes a .wasm, and
# is built from nixpkgs otherwise. Queries are the repository's own, at the same version,
# or nvim-treesitter's (nvim below, pinned by commit) where the repository has none.
#
# A language is chosen for a file (web/src/filetype.ts) by its name (names: regular
# expressions in JavaScript's syntax, matched against the whole file name without its
# directory), then its extension (extensions), then for a file without one, the
# interpreter its #! line runs (interpreters, without a trailing version: python3 is
# python). The build fails on a name that isn't a valid regular expression.
#
# A language as people and queries name it (a fence's info string, an injection's
# language) is found by the language's name or one of its aliases, then by its extensions,
# ignoring case. The build fails on a name or alias that two languages share.
#
# pattern_precedence is which pattern counts where two capture the same node: "first" (the default, the
# tree-sitter CLI's convention, which grammar repositories write their queries for) or
# "last" (Neovim's, for queries taken from nvim-treesitter). It orders patterns: captures
# of one pattern on one node keep their written order, the first winning. The build fails
# on another.
#
# injections are the language's injection queries (which ranges of a file are in another
# language, such as a markdown fence's), where its repository has them. Not diff's: they
# name the language by a file name (injection.filename), which the worker doesn't follow.
#
# The output holds <lang>/<version>/parser-<hash>.wasm, highlights-<hash>.scm and, where
# there are injections, injections-<hash>.scm (a language's queries joined in the order
# listed; <hash> is the start of the file's SHA-256, so a rebuild that changes the bytes
# gets a new name), and grammars.lock.json, which maps each language to those paths and
# the rules above. CI uploads the files to R2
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
  builtInjections = name: [ "${(parser name).src}/queries/injections.scm" ];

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
    hcl = release {
      repo = "tree-sitter-hcl";
      owner = "tree-sitter-grammars";
      version = "v1.2.0";
      srcHash = "sha256-Kq0KtkF6xtZcN2s8KzYGyguJH2iOTlA2WRytZ+KGTUE=";
      wasm = {
        "tree-sitter-hcl.wasm" = "sha256-L5rPY+fCYyFfKD4s8PTru5v6d/WOGPpCuRCUviATcqc=";
        "tree-sitter-terraform.wasm" = "sha256-WdvLsPCOt4t483UQg0VZpIzlydSGbJeNYsY5B5ZGHLU=";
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
        "tree-sitter-markdown_inline.wasm" = "sha256-Yt5COxHm5ra7afY76ay1G5RZFKUDn9mx2g7Kq3o5xvM=";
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
    c_0_23 = release {
      repo = "tree-sitter-c";
      version = "v0.23.1";
      srcHash = "sha256-DcW6KZVTjJtPx0iNXvizeAXWW8iaShKGF4+sHrwXPvs=";
    };
    c_sharp = release {
      repo = "tree-sitter-c-sharp";
      version = "v0.25.0";
      srcHash = "sha256-9uLuI5EwUSyMRPqpyGUkqSIS5OkNZLXYQ3+6v3W+5/s=";
      wasm = {
        "tree-sitter-c_sharp.wasm" = "sha256-S+IEEbgH9yJF4zn/r7jPuf/MHocCIe2D8VvRQCyTsrU=";
      };
    };
    cpp = release {
      repo = "tree-sitter-cpp";
      version = "v0.23.4";
      srcHash = "sha256-tP5Tu747V8QMCEBYwOEmMQUm8OjojpJdlRmjcJTbe2k=";
      wasm = {
        "tree-sitter-cpp.wasm" = "sha256-F06w3rdbLseIG8rNqfmVZI2OaDlW5cImfmmrbcUD/L8=";
      };
    };
    jsdoc = release {
      repo = "tree-sitter-jsdoc";
      version = "v0.25.0";
      srcHash = "sha256-xjLC56NiOwwb5BJ2DLiG3rknMR3rrcYrPuHI24NVL+M=";
      wasm = {
        "tree-sitter-jsdoc.wasm" = "sha256-VTDmMP1CQkscAm7EsrJg/xtzt4twQCOawz1L4iqbInE=";
      };
    };
    r = release {
      repo = "tree-sitter-r";
      owner = "r-lib";
      version = "v1.3.0";
      srcHash = "sha256-KSmrEe1W7gAowfVz9wVqfgm7p1ekMiLLrjdPuMX0Rb8=";
      wasm = {
        "tree-sitter-r.wasm" = "sha256-PkBuJ87AWmC6MoHi2gIRhyALg9FS2esNzwpzHL+8wo0=";
      };
    };
    regex = release {
      repo = "tree-sitter-regex";
      version = "v0.25.0";
      srcHash = "sha256-bR0K6SR19QuQwDUic+CJ69VQTSGqry5a5IOpPTVJFlo=";
      wasm = {
        "tree-sitter-regex.wasm" = "sha256-5jwo46AjYU4U8ghrDYGOGQI56+Wy/M5+ZKmUAJHYOnk=";
      };
    };
    swift = release {
      repo = "tree-sitter-swift";
      owner = "alex-pinkus";
      version = "0.7.3";
      srcHash = "sha256-Vjv2VleH3pweHNEdDBE41FvCCgBEFeEZVP6gZvkdjv4=";
      wasm = {
        "tree-sitter-swift.wasm" = "sha256-Alin7xcwOoB5/+B0izWD1ZZWtcPoZT/Ke2RRs+ZonrI=";
      };
    };
    xml = release {
      repo = "tree-sitter-xml";
      owner = "tree-sitter-grammars";
      version = "v0.7.0";
      srcHash = "sha256-/0IQsTkvFQOWnkLc2srjg2bn1sB1sNA6Sm3nwKGUDj4=";
      wasm = {
        "tree-sitter-xml.wasm" = "sha256-mVAyf4VCo9Vj/kGSqgWYalPm/WrcpRjLsaFpnLyJcK0=";
        "tree-sitter-dtd.wasm" = "sha256-8565aAaCN3WFm6Vcd344xdlMv41OB2MfYNd9i9qSBQE=";
      };
    };
  };

  nvim = pkgs.fetchFromGitHub {
    owner = "nvim-treesitter";
    repo = "nvim-treesitter";
    rev = "86aced22ca05014fedb7253581eda0f50a36ee05";
    hash = "sha256-4j8gjRtfPiPWtzSZksHKIzoL9jspN+bPxEuOTbNriZc=";
  };
  nvimQuery = lang: file: "${nvim}/runtime/queries/${lang}/${file}";

  # The release's own grammar.
  fromRelease = rel: asset: {
    inherit (rel) version;
    wasm = rel.wasm.${asset};
  };
  query = rel: file: "${rel.src}/queries/${file}";

  # TypeScript's queries extend the JavaScript ones of the version it was released with
  # (r.javascript_0_23), and its injections are theirs. They are joined in the repository's
  # order, TypeScript's first, except that tsx's JSX queries go after the JavaScript ones,
  # as javascript's own do, so that a tag isn't a variable where the last pattern counts.
  # hcl and terraform have no queries of
  # their own; they are nvim-treesitter's, which use no Neovim-only predicates and are
  # written for the last pattern to win. terraform's say "; inherits: hcl", so hcl's are
  # joined before them, and its injections are hcl's.
  # markdown-inline is markdown's inline content (paragraphs, headings), which markdown
  # injects; it has no files.
  languages = [
    {
      name = "bash";
      aliases = [
        "shell"
        "zsh"
      ];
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
      pattern_precedence = "last";
      grammar = fromRelease r.c "tree-sitter-c.wasm";
      highlights = [ (query r.c "highlights.scm") ];
      extensions = [
        "c"
        "h"
      ];
    }
    {
      name = "cmake";
      pattern_precedence = "last";
      injections = builtInjections "cmake";
      grammar = built "cmake";
      highlights = builtHighlights "cmake";
      extensions = [ "cmake" ];
      names = [ "CMakeLists\\.txt" ];
    }
    {
      name = "css";
      pattern_precedence = "last";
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
      aliases = [ "docker" ];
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
      pattern_precedence = "last";
      injections = [ (query r.elixir "injections.scm") ];
      grammar = fromRelease r.elixir "tree-sitter-elixir.wasm";
      highlights = [ (query r.elixir "highlights.scm") ];
      extensions = [
        "ex"
        "exs"
      ];
      names = [ "mix\\.lock" ];
      interpreters = [ "elixir" ];
    }
    {
      name = "go";
      aliases = [ "golang" ];
      grammar = fromRelease r.go "tree-sitter-go.wasm";
      highlights = [ (query r.go "highlights.scm") ];
      extensions = [ "go" ];
    }
    {
      name = "haskell";
      injections = [ (query r.haskell "injections.scm") ];
      grammar = fromRelease r.haskell "tree-sitter-haskell.wasm";
      highlights = [ (query r.haskell "highlights.scm") ];
      extensions = [ "hs" ];
      interpreters = [
        "runghc"
        "runhaskell"
      ];
    }
    {
      name = "hcl";
      pattern_precedence = "last";
      injections = [ (nvimQuery "hcl" "injections.scm") ];
      grammar = fromRelease r.hcl "tree-sitter-hcl.wasm";
      highlights = [ (nvimQuery "hcl" "highlights.scm") ];
      extensions = [
        "hcl"
        "nomad"
      ];
    }
    {
      name = "html";
      injections = [ (query r.html "injections.scm") ];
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
      pattern_precedence = "last";
      grammar = fromRelease r.java "tree-sitter-java.wasm";
      highlights = [ (query r.java "highlights.scm") ];
      extensions = [ "java" ];
    }
    {
      name = "javascript";
      pattern_precedence = "last";
      injections = [ (query r.javascript "injections.scm") ];
      aliases = [ "node" ];
      grammar = fromRelease r.javascript "tree-sitter-javascript.wasm";
      highlights = map (query r.javascript) [
        "highlights.scm"
        "highlights-jsx.scm"
        "highlights-params.scm"
      ];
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
      pattern_precedence = "last";
      grammar = fromRelease r.kotlin "tree-sitter-kotlin.wasm";
      highlights = [ (query r.kotlin "highlights.scm") ];
      extensions = [
        "kt"
        "kts"
      ];
    }
    {
      name = "lua";
      pattern_precedence = "last";
      injections = [ (query r.lua "injections.scm") ];
      grammar = fromRelease r.lua "tree-sitter-lua.wasm";
      highlights = [ (query r.lua "highlights.scm") ];
      extensions = [ "lua" ];
      interpreters = [
        "lua"
        "luajit"
      ];
    }
    {
      name = "make";
      pattern_precedence = "last";
      injections = builtInjections "make";
      aliases = [ "makefile" ];
      grammar = built "make";
      highlights = builtHighlights "make";
      extensions = [ "mk" ];
      names = [ "(GNU)?[Mm]akefile(\\..+)?" ];
      interpreters = [ "make" ];
    }
    {
      name = "markdown";
      injections = [ "${r.markdown.src}/tree-sitter-markdown/queries/injections.scm" ];
      grammar = fromRelease r.markdown "tree-sitter-markdown.wasm";
      highlights = [ "${r.markdown.src}/tree-sitter-markdown/queries/highlights.scm" ];
      extensions = [
        "md"
        "markdown"
      ];
    }
    {
      name = "markdown-inline";
      grammar = fromRelease r.markdown "tree-sitter-markdown_inline.wasm";
      highlights = [ "${r.markdown.src}/tree-sitter-markdown-inline/queries/highlights.scm" ];
      injections = [ "${r.markdown.src}/tree-sitter-markdown-inline/queries/injections.scm" ];
      aliases = [ "markdown_inline" ];
      extensions = [ ];
    }
    {
      name = "nix";
      injections = builtInjections "nix";
      grammar = built "nix";
      highlights = builtHighlights "nix";
      extensions = [ "nix" ];
    }
    {
      name = "ocaml";
      pattern_precedence = "last";
      grammar = fromRelease r.ocaml "tree-sitter-ocaml.wasm";
      highlights = [ (query r.ocaml "highlights.scm") ];
      extensions = [
        "ml"
        "atd"
      ];
      interpreters = [ "ocaml" ];
    }
    {
      name = "ocaml-interface";
      pattern_precedence = "last";
      grammar = fromRelease r.ocaml "tree-sitter-ocaml_interface.wasm";
      highlights = [ (query r.ocaml "highlights.scm") ];
      extensions = [ "mli" ];
    }
    {
      name = "php";
      pattern_precedence = "last";
      injections = [ (query r.php "injections.scm") ];
      grammar = fromRelease r.php "tree-sitter-php.wasm";
      highlights = [ (query r.php "highlights.scm") ];
      extensions = [ "php" ];
      interpreters = [ "php" ];
    }
    {
      name = "powershell";
      aliases = [
        "ps1"
        "pwsh"
        "posh"
      ];
      grammar = built "powershell";
      highlights = builtHighlights "powershell";
      extensions = [
        "ps1"
        "psm1"
        "psd1"
      ];
      interpreters = [
        "pwsh"
        "powershell"
      ];
    }
    {
      name = "proto";
      pattern_precedence = "last";
      injections = builtInjections "proto";
      aliases = [ "protobuf" ];
      grammar = built "proto";
      highlights = builtHighlights "proto";
      extensions = [ "proto" ];
    }
    {
      name = "python";
      pattern_precedence = "last";
      aliases = [ "python3" ];
      grammar = fromRelease r.python "tree-sitter-python.wasm";
      highlights = [ (query r.python "highlights.scm") ];
      extensions = [
        "py"
        "pyi"
      ];
      interpreters = [ "python" ];
    }
    {
      name = "ruby";
      pattern_precedence = "last";
      grammar = fromRelease r.ruby "tree-sitter-ruby.wasm";
      highlights = [ (query r.ruby "highlights.scm") ];
      extensions = [ "rb" ];
      names = [ "(Gem|Rake)file" ];
      interpreters = [ "ruby" ];
    }
    {
      name = "rust";
      pattern_precedence = "last";
      injections = [ (query r.rust "injections.scm") ];
      grammar = fromRelease r.rust "tree-sitter-rust.wasm";
      highlights = [ (query r.rust "highlights.scm") ];
      extensions = [ "rs" ];
    }
    {
      name = "scala";
      pattern_precedence = "last";
      grammar = fromRelease r.scala "tree-sitter-scala.wasm";
      highlights = [ (query r.scala "highlights.scm") ];
      extensions = [
        "scala"
        "sc"
        "sbt"
      ];
      interpreters = [ "scala" ];
    }
    {
      name = "sql";
      pattern_precedence = "last";
      grammar = built "sql";
      highlights = builtHighlights "sql";
      extensions = [ "sql" ];
    }
    {
      name = "terraform";
      pattern_precedence = "last";
      aliases = [
        "tf"
        "tfvars"
      ];
      injections = [ (nvimQuery "hcl" "injections.scm") ];
      grammar = fromRelease r.hcl "tree-sitter-terraform.wasm";
      highlights = [
        (nvimQuery "hcl" "highlights.scm")
        (nvimQuery "terraform" "highlights.scm")
      ];
      extensions = [
        "tf"
        "tfvars"
        "tofu"
      ];
      names = [ ".+\\.tftest\\.hcl" ];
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
      pattern_precedence = "last";
      injections = [ (query r.javascript_0_23 "injections.scm") ];
      grammar = fromRelease r.typescript "tree-sitter-tsx.wasm";
      highlights = [
        (query r.typescript "highlights.scm")
        (query r.javascript_0_23 "highlights.scm")
        (query r.javascript_0_23 "highlights-jsx.scm")
      ];
      extensions = [ "tsx" ];
    }
    {
      name = "typescript";
      pattern_precedence = "last";
      injections = [ (query r.javascript_0_23 "injections.scm") ];
      grammar = fromRelease r.typescript "tree-sitter-typescript.wasm";
      highlights = [
        (query r.typescript "highlights.scm")
        (query r.javascript_0_23 "highlights.scm")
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
      pattern_precedence = "last";
      grammar = fromRelease r.yaml "tree-sitter-yaml.wasm";
      highlights = [ (query r.yaml "highlights.scm") ];
      extensions = [
        "yml"
        "yaml"
      ];
    }
    {
      name = "zig";
      pattern_precedence = "last";
      injections = [ (query r.zig "injections.scm") ];
      grammar = fromRelease r.zig "tree-sitter-zig.wasm";
      highlights = [ (query r.zig "highlights.scm") ];
      extensions = [
        "zig"
        "zon"
      ];
    }
    {
      name = "c-sharp";
      pattern_precedence = "last";
      injections = [ (query r.c_sharp "injections.scm") ];
      aliases = [
        "csharp"
        "cs"
        "c#"
      ];
      grammar = fromRelease r.c_sharp "tree-sitter-c_sharp.wasm";
      highlights = [ (query r.c_sharp "highlights.scm") ];
      extensions = [
        "cs"
        "csx"
      ];
    }
    {
      name = "clojure";
      grammar = built "clojure";
      highlights = builtHighlights "clojure";
      extensions = [
        "clj"
        "cljs"
        "cljc"
        "edn"
      ];
      interpreters = [
        "clojure"
        "bb"
      ];
    }
    {
      name = "cpp";
      pattern_precedence = "last";
      injections = [ (query r.cpp "injections.scm") ];
      aliases = [ "c++" ];
      grammar = fromRelease r.cpp "tree-sitter-cpp.wasm";
      highlights = [
        (query r.c_0_23 "highlights.scm")
        (query r.cpp "highlights.scm")
      ];
      extensions = [
        "cpp"
        "cc"
        "cxx"
        "c++"
        "hpp"
        "hh"
        "hxx"
        "h++"
      ];
    }
    {
      name = "dart";
      pattern_precedence = "last";
      grammar = built "dart";
      highlights = builtHighlights "dart";
      extensions = [ "dart" ];
    }
    {
      name = "dtd";
      pattern_precedence = "last";
      grammar = fromRelease r.xml "tree-sitter-dtd.wasm";
      highlights = [ "${r.xml.src}/queries/dtd/highlights.scm" ];
      extensions = [ "dtd" ];
    }
    {
      name = "elm";
      pattern_precedence = "last";
      injections = builtInjections "elm";
      grammar = built "elm";
      highlights = builtHighlights "elm";
      extensions = [ "elm" ];
    }
    {
      name = "erlang";
      pattern_precedence = "last";
      grammar = built "erlang";
      highlights = builtHighlights "erlang";
      extensions = [
        "erl"
        "hrl"
        "escript"
      ];
      names = [ "rebar\\.config" ];
      interpreters = [ "escript" ];
    }
    {
      name = "fish";
      grammar = built "fish";
      highlights = builtHighlights "fish";
      extensions = [ "fish" ];
      interpreters = [ "fish" ];
    }
    {
      name = "gleam";
      pattern_precedence = "last";
      injections = builtInjections "gleam";
      grammar = built "gleam";
      highlights = builtHighlights "gleam";
      extensions = [ "gleam" ];
    }
    {
      name = "graphql";
      grammar = built "graphql";
      highlights = [ "${(parser "graphql").src}/queries/graphql/highlights.scm" ];
      extensions = [
        "graphql"
        "gql"
      ];
    }
    {
      name = "jsdoc";
      grammar = fromRelease r.jsdoc "tree-sitter-jsdoc.wasm";
      highlights = [ (query r.jsdoc "highlights.scm") ];
      extensions = [ ];
    }
    {
      name = "r";
      pattern_precedence = "last";
      grammar = fromRelease r.r "tree-sitter-r.wasm";
      highlights = [ (query r.r "highlights.scm") ];
      extensions = [ "r" ];
      interpreters = [ "Rscript" ];
    }
    {
      name = "regex";
      aliases = [ "regexp" ];
      grammar = fromRelease r.regex "tree-sitter-regex.wasm";
      highlights = [ (query r.regex "highlights.scm") ];
      extensions = [ ];
    }
    {
      name = "svelte";
      grammar = built "svelte";
      highlights = builtHighlights "svelte";
      extensions = [ "svelte" ];
    }
    {
      name = "swift";
      pattern_precedence = "last";
      injections = [ (query r.swift "injections.scm") ];
      grammar = fromRelease r.swift "tree-sitter-swift.wasm";
      highlights = [ (query r.swift "highlights.scm") ];
      extensions = [ "swift" ];
      interpreters = [ "swift" ];
    }
    {
      name = "xml";
      pattern_precedence = "last";
      grammar = fromRelease r.xml "tree-sitter-xml.wasm";
      highlights = [ "${r.xml.src}/queries/xml/highlights.scm" ];
      extensions = [
        "xml"
        "xsd"
        "xsl"
        "xslt"
        "svg"
        "plist"
        "csproj"
        "fsproj"
        "vbproj"
        "props"
        "targets"
        "xaml"
        "resx"
        "config"
        "nuspec"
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
        aliases = l.aliases or [ ];
        pattern_precedence = l.pattern_precedence or "first";
      };
      injections = l.injections or [ ];
    in
    ''
      mkdir -p "$out/${dir}"
      cat ${lib.escapeShellArgs l.highlights} > highlights.scm
      wasm="${dir}/parser-$(sha256sum ${l.grammar.wasm} | cut -c1-16).wasm"
      scm="${dir}/highlights-$(sha256sum highlights.scm | cut -c1-16).scm"
      cp ${l.grammar.wasm} "$out/$wasm"
      mv highlights.scm "$out/$scm"
      injections=null
      ${lib.optionalString (injections != [ ]) ''
        cat ${lib.escapeShellArgs injections} > injections.scm
        inj="${dir}/injections-$(sha256sum injections.scm | cut -c1-16).scm"
        mv injections.scm "$out/$inj"
        injections="\"$inj\""
      ''}
      jq --arg name ${l.name} --arg wasm "$wasm" --arg scm "$scm" --argjson injections "$injections" \
        --argjson rules ${lib.escapeShellArg rules} \
        '.[$name] = $rules + {wasm: $wasm, highlights: $scm, injections: $injections}' lock.json > next.json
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
      const named = new Map();
      for (const [name, l] of Object.entries(lock)) {
        if (l.pattern_precedence !== "first" && l.pattern_precedence !== "last") { console.error(name + ": pattern_precedence is " + l.pattern_precedence + ", not first or last"); process.exitCode = 1; }
        for (const n of l.names) {
          try { new RegExp(n); } catch (e) { console.error(name + ": " + e.message); process.exitCode = 1; }
        }
        for (const a of [name, ...l.aliases]) {
          const key = a.toLowerCase();
          if (named.has(key)) { console.error(a + " names both " + named.get(key) + " and " + name); process.exitCode = 1; }
          named.set(key, name);
        }
      }
    '
    jq -S . lock.json > "$out/grammars.lock.json"
  ''
