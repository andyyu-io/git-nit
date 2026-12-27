OUT ?= .

.PHONY: scip
scip: web/node_modules
	dune build --root .
	DUNE_ROOT=$$(git rev-parse --show-toplevel) ./_build/default/bin/lsp2scip/lsp2scip.exe --jobs 8 --output $(OUT)/ocaml.scip --language ml=ocaml --language mli=ocaml.interface -- ocamllsp
	npx --yes @sourcegraph/scip-typescript@0.6.2 index --cwd web --output $(OUT)/web.scip

web/node_modules:
	cd web && npm ci
