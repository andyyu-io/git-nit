use std::collections::{BTreeMap, BTreeSet};
use std::num::NonZeroUsize;
use std::sync::Mutex;
use std::thread;

use anyhow::{Context, Result};
use lsp_server::ResponseError;
use lsp_types::request::{GotoDeclaration, GotoDefinition};
use lsp_types::{Location, Position, SemanticTokenType};

use crate::client::{Client, Encoding, Token};
use crate::project::{FileId, Project};

/// Where something is defined, which is also what identifies it.
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Site {
    pub file: FileId,
    pub position: Position,
}

pub enum Resolution {
    InProject(Vec<Site>),
    /// In a library, or in a file git doesn't track.
    OutsideProject,
    /// Servers also answer this for a definition's own name and for builtins.
    NoDefinition(Option<ResponseError>),
}

pub struct Identifier {
    pub site: Site,
    pub length: u32,
    pub resolution: Resolution,
}

pub struct Resolved {
    /// Of every position and length in the identifiers.
    pub encoding: Encoding,
    /// In file and position order.
    pub identifiers: Vec<Identifier>,
    /// From where something is declared to its definition elsewhere. Servers only tell us from a
    /// use in another file, so a declaration nothing uses is missing.
    pub declarations: BTreeSet<Declaration>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub struct Declaration {
    pub site: Site,
    pub definition: Site,
}

/// Splits the files between `jobs` servers.
pub fn resolve(project: &Project, server: &[String], jobs: NonZeroUsize) -> Result<Resolved> {
    let queue = Mutex::new(project.ids());
    let parts = thread::scope(|scope| {
        let workers: Vec<_> = (0..jobs.get())
            .map(|_| scope.spawn(|| resolve_files(project, server, &queue)))
            .collect();
        workers
            .into_iter()
            .map(|worker| worker.join().expect("a worker panicked"))
            .collect::<Result<Vec<_>>>()
    })?;
    let mut all = parts
        .into_iter()
        .reduce(|mut all, part| {
            assert_eq!(
                all.encoding, part.encoding,
                "every server is the same command"
            );
            all.identifiers.extend(part.identifiers);
            all.declarations.extend(part.declarations);
            all
        })
        .expect("there is at least one server");
    all.identifiers.sort_by_key(|identifier| identifier.site);
    Ok(all)
}

fn resolve_files(
    project: &Project,
    server: &[String],
    queue: &Mutex<impl Iterator<Item = FileId>>,
) -> Result<Resolved> {
    let mut client = Client::start(server, &project.root)?;
    let mut resolved = Resolved {
        encoding: client.encoding(),
        identifiers: Vec::new(),
        declarations: BTreeSet::new(),
    };
    loop {
        let next = queue.lock().expect("a worker panicked").next();
        let Some(file) = next else {
            return Ok(resolved);
        };
        resolve_file(&mut client, project, file, &mut resolved)
            .with_context(|| format!("could not index {}", project.file(file).path))?;
    }
}

fn resolve_file(
    client: &mut Client,
    project: &Project,
    file: FileId,
    resolved: &mut Resolved,
) -> Result<()> {
    let source = project.file(file);
    client.open(&source.uri, &source.language, &source.text)?;
    let mut used_from = BTreeMap::new();
    for token in client.tokens(&source.uri)? {
        if !names_something(&token) {
            continue;
        }
        let resolution = match client.locate::<GotoDefinition>(&source.uri, token.position)? {
            Ok(locations) => resolution(project, &locations),
            Err(error) => Resolution::NoDefinition(Some(error)),
        };
        if let Resolution::InProject(definitions) = &resolution {
            for definition in definitions.iter().filter(|site| site.file != file) {
                used_from.entry(*definition).or_insert(token.position);
            }
        }
        resolved.identifiers.push(Identifier {
            site: Site {
                file,
                position: token.position,
            },
            length: token.length,
            resolution,
        });
    }
    for (definition, position) in used_from {
        let declared = client
            .locate::<GotoDeclaration>(&source.uri, position)?
            .unwrap_or_default();
        let sites = sites(project, &declared)
            .into_iter()
            .filter(|site| *site != definition);
        resolved
            .declarations
            .extend(sites.map(|site| Declaration { site, definition }));
    }
    client.close(&source.uri)
}

fn resolution(project: &Project, locations: &[Location]) -> Resolution {
    let sites = sites(project, locations);
    match (locations, sites.is_empty()) {
        ([], _) => Resolution::NoDefinition(None),
        (_, true) => Resolution::OutsideProject,
        (_, false) => Resolution::InProject(sites),
    }
}

fn sites(project: &Project, locations: &[Location]) -> Vec<Site> {
    let site = |location: &Location| {
        let file = project.find(&location.uri)?;
        Some(Site {
            file,
            position: location.range.start,
        })
    };
    locations.iter().filter_map(site).collect()
}

fn names_something(token: &Token) -> bool {
    ![
        SemanticTokenType::KEYWORD,
        SemanticTokenType::COMMENT,
        SemanticTokenType::STRING,
        SemanticTokenType::NUMBER,
        SemanticTokenType::REGEXP,
    ]
    .contains(&token.kind)
}
