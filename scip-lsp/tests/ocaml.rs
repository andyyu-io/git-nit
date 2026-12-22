use std::path::Path;
use std::process::{Command, Output};

use protobuf::Message;
use scip::types::{Index, PositionEncoding, SymbolRole};
use tempfile::TempDir;

const LIBRARY: &str = "\
let greet name = \"hello \" ^ name
module First = struct let t = 1 end
module Second = struct let t = 2 end
type point = { x : int; y : int }
let sum { x; y } = x + y
";

const INTERFACE: &str = "\
val greet : string -> string
module First : sig val t : int end
module Second : sig val t : int end
type point = { x : int; y : int }
val sum : point -> int
";

const CALLER: &str = "\
let greeting = Library.greet \"you\"
let first = Library.First.t
let second = Library.Second.t
let accented = (\"é𝒳\", Library.greet greeting)
let shadowed = let a = 1 in let a = a + 1 in a
";

fn run(directory: &Path, program: &str, arguments: &[&str]) {
    let output = Command::new(program)
        .args(arguments)
        .current_dir(directory)
        .env("DUNE_CACHE", "disabled")
        .output()
        .unwrap_or_else(|error| panic!("could not run {program}: {error}"));
    assert!(output.status.success(), "{program}: {output:?}");
}

fn project() -> TempDir {
    let directory = tempfile::tempdir().unwrap();
    let files = [
        ("dune-project", "(lang dune 3.0)"),
        ("dune", "(library (name sample) (wrapped false))"),
        ("library.ml", LIBRARY),
        ("library.mli", INTERFACE),
        ("caller.ml", CALLER),
    ];
    for (name, text) in files {
        std::fs::write(directory.path().join(name), text).unwrap();
    }
    run(directory.path(), "git", &["init", "--quiet"]);
    run(directory.path(), "git", &["add", "."]);
    directory
}

fn built_project() -> TempDir {
    let directory = project();
    run(directory.path(), "dune", &["build", "--root", "."]);
    directory
}

fn scip_lsp(directory: &Path, arguments: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_scip-lsp"))
        .args(arguments)
        .current_dir(directory)
        .output()
        .unwrap()
}

const OCAML: [&str; 4] = [
    "--language",
    "ml=ocaml",
    "--language",
    "mli=ocaml.interface",
];

fn index(directory: &Path) -> Index {
    let output = scip_lsp(directory, &[&OCAML[..], &["--", "ocamllsp"]].concat());
    assert!(output.status.success(), "{output:?}");
    Index::parse_from_bytes(&std::fs::read(directory.join("index.scip")).unwrap()).unwrap()
}

fn failure(directory: &Path, arguments: &[&str]) -> String {
    let output = scip_lsp(directory, arguments);
    assert!(!output.status.success(), "{output:?}");
    String::from_utf8(output.stderr).unwrap()
}

/// A path, and a range in it as SCIP writes one: line, start, end.
type Place = (String, Vec<i32>);

fn place(path: &str, line: i32, start: i32, end: i32) -> Place {
    (path.into(), vec![line, start, end])
}

fn places(index: &Index, symbol: &str, definitions: bool) -> Vec<Place> {
    let mut found = Vec::new();
    for document in &index.documents {
        for occurrence in &document.occurrences {
            let is_definition = occurrence.symbol_roles & SymbolRole::Definition as i32 != 0;
            if occurrence.symbol == symbol && is_definition == definitions {
                found.push((document.relative_path.clone(), occurrence.range.clone()));
            }
        }
    }
    found
}

fn symbols_at(index: &Index, (path, range): &Place) -> Vec<String> {
    let document = index
        .documents
        .iter()
        .find(|document| document.relative_path == *path)
        .unwrap();
    document
        .occurrences
        .iter()
        .filter(|occurrence| occurrence.range == *range)
        .map(|occurrence| occurrence.symbol.clone())
        .collect()
}

fn definitions_of(index: &Index, at: &Place) -> Vec<Place> {
    symbols_at(index, at)
        .iter()
        .flat_map(|symbol| places(index, symbol, true))
        .collect()
}

#[test]
fn resolves_names_across_files_and_scopes() {
    let directory = built_project();
    let index = index(directory.path());
    let greet = place("library.ml", 0, 4, 9);
    for document in &index.documents {
        let encoding = document.position_encoding.enum_value();
        assert_eq!(
            encoding,
            Ok(PositionEncoding::UTF8CodeUnitOffsetFromLineStart)
        );
    }
    let cases = [
        (
            "another file's value",
            place("caller.ml", 0, 23, 28),
            greet.clone(),
        ),
        (
            "a value after non-ASCII text",
            place("caller.ml", 3, 34, 39),
            greet.clone(),
        ),
        (
            "an interface's value",
            place("library.mli", 0, 4, 9),
            greet.clone(),
        ),
        (
            "First.t",
            place("caller.ml", 1, 26, 27),
            place("library.ml", 1, 26, 27),
        ),
        (
            "Second.t",
            place("caller.ml", 2, 28, 29),
            place("library.ml", 2, 27, 28),
        ),
        (
            "a parameter",
            place("library.ml", 0, 28, 32),
            place("library.ml", 0, 10, 14),
        ),
        (
            "a punned field",
            place("library.ml", 4, 19, 20),
            place("library.ml", 4, 10, 11),
        ),
        (
            "the outer a",
            place("caller.ml", 4, 36, 37),
            place("caller.ml", 4, 19, 20),
        ),
        (
            "the inner a",
            place("caller.ml", 4, 45, 46),
            place("caller.ml", 4, 32, 33),
        ),
    ];
    for (name, reference, definition) in cases {
        assert_eq!(definitions_of(&index, &reference), [definition], "{name}");
    }
    let symbols = symbols_at(&index, &greet);
    assert_eq!(symbols.len(), 1);
    assert_eq!(
        places(&index, &symbols[0], false),
        [
            place("caller.ml", 0, 23, 28),
            place("caller.ml", 3, 34, 39),
            place("library.mli", 0, 4, 9),
        ]
    );
}

#[test]
fn a_module_resolves_to_the_start_of_its_file() {
    let directory = built_project();
    let index = index(directory.path());
    assert_eq!(
        definitions_of(&index, &place("caller.ml", 0, 15, 22)),
        [place("library.ml", 0, 0, 0)]
    );
}

#[test]
fn the_number_of_servers_does_not_change_the_index() {
    let directory = built_project();
    let indexed_by = |jobs: &str| {
        let arguments = [&OCAML[..], &["--jobs", jobs, "--", "ocamllsp"]].concat();
        let output = scip_lsp(directory.path(), &arguments);
        assert!(output.status.success(), "{output:?}");
        std::fs::read(directory.path().join("index.scip")).unwrap()
    };
    assert_eq!(indexed_by("1"), indexed_by("3"));
}

#[test]
fn refuses_what_it_cannot_index() {
    let directory = project();
    let with_server = |server: &'static str| [&OCAML[..], &["--", server]].concat();
    let cases = [
        (
            with_server("no-such-server"),
            "could not start the server no-such-server",
        ),
        (with_server("true"), "the server"),
        (
            vec!["--language", "py=python", "--", "ocamllsp"],
            "git tracks no files",
        ),
        (
            vec!["--language", "ml", "--", "ocamllsp"],
            "expected EXTENSION=LANGUAGE_ID",
        ),
        (
            vec![
                "--root",
                "absent",
                "--language",
                "ml=ocaml",
                "--",
                "ocamllsp",
            ],
            "no directory absent",
        ),
    ];
    for (arguments, message) in cases {
        let error = failure(directory.path(), &arguments);
        assert!(error.contains(message), "{arguments:?}: {error}");
    }
    assert!(!directory.path().join("index.scip").exists());
}
