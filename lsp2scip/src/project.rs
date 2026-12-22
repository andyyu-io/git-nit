use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::Command;

use anyhow::{Context, Result, anyhow, bail};
use lsp_types::{Position, Uri};
use url::Url;

use crate::client::Encoding;

/// Which language id the server expects for a file extension.
#[derive(Debug, Clone)]
pub struct Language {
    pub extension: String,
    pub id: String,
}

impl std::str::FromStr for Language {
    type Err = String;

    fn from_str(text: &str) -> Result<Language, String> {
        match text.split_once('=') {
            Some((extension, id)) if !extension.is_empty() && !id.is_empty() => Ok(Language {
                extension: extension.into(),
                id: id.into(),
            }),
            _ => Err("expected EXTENSION=LANGUAGE_ID, such as ml=ocaml".into()),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct FileId(usize);

pub struct SourceFile {
    pub path: String,
    pub uri: Uri,
    pub language: String,
    pub text: String,
}

impl SourceFile {
    /// Empty when the file has no such range.
    pub fn text_at(&self, position: Position, length: u32, encoding: Encoding) -> String {
        let line = self
            .text
            .split('\n')
            .nth(position.line as usize)
            .unwrap_or_default();
        let (start, length) = (position.character as usize, length as usize);
        match encoding {
            Encoding::Utf8 => {
                let bytes: Vec<u8> = line.bytes().skip(start).take(length).collect();
                String::from_utf8_lossy(&bytes).into_owned()
            }
            Encoding::Utf16 => {
                let units: Vec<u16> = line.encode_utf16().skip(start).take(length).collect();
                String::from_utf16_lossy(&units)
            }
        }
    }
}

pub struct Project {
    pub root: Url,
    files: Vec<SourceFile>,
    by_path: HashMap<PathBuf, FileId>,
}

impl Project {
    pub fn open(root: &Path, languages: &[Language]) -> Result<Project> {
        let root = root
            .canonicalize()
            .with_context(|| format!("no directory {}", root.display()))?;
        let mut files = Vec::new();
        let mut by_path = HashMap::new();
        for path in tracked_files(&root)? {
            let extension = Path::new(&path)
                .extension()
                .and_then(|extension| extension.to_str());
            let Some(language) = languages
                .iter()
                .find(|language| Some(language.extension.as_str()) == extension)
            else {
                continue;
            };
            let absolute = root.join(&path);
            let text = std::fs::read_to_string(&absolute)
                .with_context(|| format!("could not read {path}"))?;
            let uri = Url::from_file_path(&absolute)
                .expect("the path is absolute")
                .as_str()
                .parse()
                .with_context(|| format!("{path} has no URI"))?;
            by_path.insert(absolute.clone(), FileId(files.len()));
            files.push(SourceFile {
                path,
                uri,
                language: language.id.clone(),
                text,
            });
        }
        if files.is_empty() {
            bail!(
                "git tracks no files with those extensions in {}",
                root.display()
            );
        }
        let root = Url::from_directory_path(&root).map_err(|()| anyhow!("the root has no URL"))?;
        Ok(Project {
            root,
            files,
            by_path,
        })
    }

    pub fn ids(&self) -> impl Iterator<Item = FileId> + use<> {
        (0..self.files.len()).map(FileId)
    }

    pub fn file(&self, id: FileId) -> &SourceFile {
        &self.files[id.0]
    }

    pub fn find(&self, uri: &Uri) -> Option<FileId> {
        let path = Url::parse(uri.as_str()).ok()?.to_file_path().ok()?;
        self.by_path.get(&path).copied()
    }
}

fn tracked_files(root: &Path) -> Result<Vec<String>> {
    let listing = Command::new("git")
        .args(["ls-files", "-z"])
        .current_dir(root)
        .output()
        .context("could not run git")?;
    if !listing.status.success() {
        bail!(
            "git ls-files failed: {}",
            String::from_utf8_lossy(&listing.stderr).trim()
        );
    }
    let mut paths: Vec<String> = String::from_utf8(listing.stdout)
        .context("a tracked path is not UTF-8")?
        .split_terminator('\0')
        .map(String::from)
        .collect();
    paths.sort();
    Ok(paths)
}
