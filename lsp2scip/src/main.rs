mod client;
mod index;
mod project;
mod resolve;

use std::collections::BTreeMap;
use std::num::NonZeroUsize;
use std::path::PathBuf;

use anyhow::{Result, anyhow, bail};
use clap::Parser;
use lsp_server::ResponseError;

use project::{Language, Project};
use resolve::{Identifier, Resolution};

/// Write a SCIP index of a project by asking its language server.
///
/// The project must be built first if its server needs that, as ocamllsp does:
///
///   lsp2scip --language ml=ocaml --language mli=ocaml.interface -- ocamllsp
#[derive(Parser)]
#[command(version, verbatim_doc_comment)]
struct Arguments {
    /// The project's directory, in a git repository
    #[arg(long, default_value = ".")]
    root: PathBuf,

    /// Where to write the index
    #[arg(long, default_value = "index.scip")]
    output: PathBuf,

    /// Index files with this extension, as this language id; can be repeated
    #[arg(
        long = "language",
        value_name = "EXTENSION=LANGUAGE_ID",
        required = true
    )]
    languages: Vec<Language>,

    /// How many servers to run at once
    #[arg(long, default_value = "4")]
    jobs: NonZeroUsize,

    /// Print why identifiers have no definition, with how many each reason covers
    #[arg(long)]
    verbose: bool,

    /// The language server's command
    #[arg(last = true, required = true)]
    server: Vec<String>,
}

fn main() -> Result<()> {
    let arguments = Arguments::parse();
    let project = Project::open(&arguments.root, &arguments.languages)?;
    let resolved = resolve::resolve(&project, &arguments.server, arguments.jobs)?;
    report(&resolved.identifiers, arguments.verbose);
    if !resolved
        .identifiers
        .iter()
        .any(|found| matches!(found.resolution, Resolution::InProject(_)))
    {
        bail!("the server found no definitions in the project; is it built?");
    }
    let index = index::build(&project, &resolved);
    scip::write_message_to_file(&arguments.output, index)
        .map_err(|error| anyhow!("could not write {}: {error}", arguments.output.display()))
}

fn report(identifiers: &[Identifier], verbose: bool) {
    let (mut inside, mut outside, mut nowhere) = (0, 0, 0);
    let mut reasons: BTreeMap<String, usize> = BTreeMap::new();
    for identifier in identifiers {
        match &identifier.resolution {
            Resolution::InProject(_) => inside += 1,
            Resolution::OutsideProject => outside += 1,
            Resolution::NoDefinition(error) => {
                nowhere += 1;
                if let Some(error) = error {
                    *reasons.entry(reason(error)).or_default() += 1;
                }
            }
        }
    }
    eprintln!(
        "{} identifiers: {inside} defined in the project, {outside} outside it, \
         {nowhere} with no definition given",
        identifiers.len()
    );
    if verbose {
        for (reason, count) in reasons {
            eprintln!("{count} times: {reason}");
        }
    }
}

fn reason(
    ResponseError {
        code,
        message,
        data,
    }: &ResponseError,
) -> String {
    match data {
        Some(data) => format!("{message} {data} ({code})"),
        None => format!("{message} ({code})"),
    }
}
