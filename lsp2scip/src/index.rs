use std::collections::BTreeMap;

use lsp_types::Position;
use protobuf::{EnumOrUnknown, MessageField};
use scip::types::{
    Document, Index, Metadata, Occurrence, PositionEncoding, SymbolInformation, SymbolRole,
    TextEncoding, ToolInfo,
};

use crate::client::Encoding;
use crate::project::{FileId, Project};
use crate::resolve::{Declaration, Identifier, Resolution, Resolved, Site};

pub fn build(project: &Project, resolved: &Resolved) -> Index {
    let mut documents: BTreeMap<FileId, Document> = project
        .ids()
        .map(|file| (file, document(project, file, resolved.encoding)))
        .collect();
    for (site, name) in definitions(project, resolved) {
        let document = document_of(&mut documents, site);
        document.occurrences.push(Occurrence {
            range: range(site.position, length(&name, resolved.encoding)),
            symbol: symbol(project, site),
            symbol_roles: SymbolRole::Definition as i32,
            ..Default::default()
        });
        document.symbols.push(SymbolInformation {
            symbol: symbol(project, site),
            display_name: name,
            ..Default::default()
        });
    }
    for (identifier, target) in references(&resolved.identifiers) {
        document_of(&mut documents, identifier.site)
            .occurrences
            .push(Occurrence {
                range: range(identifier.site.position, identifier.length),
                symbol: symbol(project, target),
                ..Default::default()
            });
    }
    let lengths = lengths(&resolved.identifiers);
    for Declaration { site, definition } in &resolved.declarations {
        let length = lengths.get(site).copied().unwrap_or_default();
        document_of(&mut documents, *site)
            .occurrences
            .push(Occurrence {
                range: range(site.position, length),
                symbol: symbol(project, *definition),
                symbol_roles: SymbolRole::ForwardDefinition as i32,
                ..Default::default()
            });
    }
    for document in documents.values_mut() {
        document
            .occurrences
            .sort_by(|a, b| (&a.range, &a.symbol).cmp(&(&b.range, &b.symbol)));
    }
    Index {
        metadata: MessageField::some(metadata(project)),
        documents: documents.into_values().collect(),
        ..Default::default()
    }
}

fn document_of(documents: &mut BTreeMap<FileId, Document>, site: Site) -> &mut Document {
    documents
        .get_mut(&site.file)
        .expect("every file has a document")
}

fn references(identifiers: &[Identifier]) -> impl Iterator<Item = (&Identifier, Site)> {
    identifiers.iter().flat_map(|identifier| {
        let targets = match &identifier.resolution {
            Resolution::InProject(targets) => targets.as_slice(),
            Resolution::OutsideProject | Resolution::NoDefinition(_) => &[],
        };
        let elsewhere = targets.iter().filter(|target| **target != identifier.site);
        elsewhere.map(move |target| (identifier, *target))
    })
}

fn lengths(identifiers: &[Identifier]) -> BTreeMap<Site, u32> {
    identifiers
        .iter()
        .map(|identifier| (identifier.site, identifier.length))
        .collect()
}

/// Everything an identifier refers to, with its name. The name is empty where the source doesn't
/// have it, as at the start of a file that is a module.
fn definitions(project: &Project, resolved: &Resolved) -> BTreeMap<Site, String> {
    let lengths = lengths(&resolved.identifiers);
    let mut names = BTreeMap::new();
    for (identifier, target) in references(&resolved.identifiers) {
        let name: &mut String = names.entry(target).or_default();
        if !name.is_empty() {
            continue;
        }
        let text_at = |site: Site, length| {
            project
                .file(site.file)
                .text_at(site.position, length, resolved.encoding)
        };
        *name = match lengths.get(&target) {
            Some(length) => text_at(target, *length),
            None => {
                let referred_as = text_at(identifier.site, identifier.length);
                let defined_as = text_at(target, identifier.length);
                if defined_as == referred_as {
                    defined_as
                } else {
                    String::new()
                }
            }
        };
    }
    names
}

fn document(project: &Project, file: FileId, encoding: Encoding) -> Document {
    let source = project.file(file);
    Document {
        language: source.language.clone(),
        relative_path: source.path.clone(),
        position_encoding: EnumOrUnknown::new(match encoding {
            Encoding::Utf8 => PositionEncoding::UTF8CodeUnitOffsetFromLineStart,
            Encoding::Utf16 => PositionEncoding::UTF16CodeUnitOffsetFromLineStart,
        }),
        ..Default::default()
    }
}

fn metadata(project: &Project) -> Metadata {
    Metadata {
        project_root: project.root.to_string(),
        text_document_encoding: EnumOrUnknown::new(TextEncoding::UTF8),
        tool_info: MessageField::some(ToolInfo {
            name: env!("CARGO_PKG_NAME").into(),
            version: env!("CARGO_PKG_VERSION").into(),
            ..Default::default()
        }),
        ..Default::default()
    }
}

fn length(text: &str, encoding: Encoding) -> u32 {
    let length = match encoding {
        Encoding::Utf8 => text.len(),
        Encoding::Utf16 => text.encode_utf16().count(),
    };
    length as u32
}

fn range(start: Position, length: u32) -> Vec<i32> {
    [start.line, start.character, start.character + length]
        .map(|n| n as i32)
        .to_vec()
}

/// Names the definition by where it is, so it's only meaningful within one index.
fn symbol(project: &Project, site: Site) -> String {
    let path = project.file(site.file).path.replace('`', "``");
    let Position { line, character } = site.position;
    format!("lsp2scip . . . `{path}`/`{line}:{character}`.")
}
