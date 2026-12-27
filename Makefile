OUT ?= .

.PHONY: scip
scip: web/node_modules
	dune build --root .
	./_build/default/bin/cmt2scip/cmt2scip.exe --output $(OUT)/ocaml.scip
	npx --yes @sourcegraph/scip-typescript@0.6.2 index --cwd web --output $(OUT)/web.scip

web/node_modules:
	cd web && npm ci
