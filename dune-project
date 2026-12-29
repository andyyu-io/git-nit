(lang dune 3.20)

(using directory-targets 0.1)

(name git_nit)

(generate_opam_files)

(source
 (github andyyu-io/git-nit))

(license MIT)

(authors "Andy Yu")

(maintainers "Andy Yu")

(package
 (name git_nit)
 (synopsis "Local code review between people and agents")
 (description
  "Review branches on your own machine, before they become pull requests. People use a web page and agents use the command line.")
 (depends
  (ocaml
   (and
    (>= 5.5)
    (< 5.6)))
  (atdgen
   (>= 4.2))
  (atdgen-runtime
   (>= 4.2))
  (caqti
   (>= 3.1))
  (caqti-driver-sqlite3
   (>= 3.1))
  (caqti-eio
   (>= 3.1))
  (cmdliner
   (>= 2.1))
  (cohttp-eio
   (>= 6.3))
  (crunch
   (>= 4.1))
  cstruct
  (eio
   (>= 1.6))
  (eio_main
   (>= 1.6))
  fmt
  (jsonrpc
   (and
    (>= 1.27)
    (< 1.28)))
  logs
  (lsp
   (and
    (>= 1.27)
    (< 1.28)))
  (merlin-lib
   (>= 5.9))
  mtime
  (ocaml-protoc
   (>= 4.1))
  (pbrt
   (>= 4.1))
  ppx_yojson_conv_lib
  ptime
  (query-json
   (>= 0.6.1))
  uri
  (yojson
   (>= 3.0))
  (alcotest :with-test)
  (sqlite3 :with-test)))
