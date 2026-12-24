# A jq-like query language as an OCaml library, which nixpkgs doesn't have.
{ pkgs, ocamlPackages }:
ocamlPackages.buildDunePackage rec {
  pname = "query-json";
  version = "0.6.1";
  src = pkgs.fetchurl {
    url = "https://github.com/davesnx/query-json/releases/download/${version}/query-json-${version}.tbz";
    sha256 = "0683e9ef60e0fddaec121b6d141dfc5ac90e321774573db9b2085e25b468f514";
  };
  nativeBuildInputs = [ ocamlPackages.menhir ];
  buildInputs = [
    ocamlPackages.cmdliner
    ocamlPackages.dune-build-info
  ];
  propagatedBuildInputs = [
    ocamlPackages.easy-format
    ocamlPackages.menhirLib
    ocamlPackages.ppx_deriving
    ocamlPackages.sedlex
    ocamlPackages.yojson
  ];
}
