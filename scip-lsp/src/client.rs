use std::io::{BufRead, BufReader, Read, Write};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::thread;
use std::time::Duration;

use anyhow::{Context, Result, anyhow, bail};
use serde::Deserialize;
use serde::de::DeserializeOwned;
use serde_json::{Value, json};
use url::Url;

const ANSWER_TIMEOUT: Duration = Duration::from_secs(120);

/// What a column counts.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Encoding {
    Utf8,
    Utf16,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Deserialize)]
pub struct Position {
    pub line: u32,
    pub character: u32,
}

#[derive(Debug)]
pub struct Token {
    pub position: Position,
    pub length: u32,
    pub kind: String,
}

#[derive(Debug, Clone, Copy)]
pub enum Wanted {
    Definition,
    /// Where an interface or header declares it, such as an .mli.
    Declaration,
}

#[derive(Debug)]
pub struct Location {
    pub uri: Url,
    pub start: Position,
}

/// The server's answer that a request failed, as opposed to the server not answering.
#[derive(Debug, Deserialize)]
pub struct Refusal {
    pub code: i64,
    pub message: String,
    /// Any detail the server adds, in its own form.
    pub data: Option<Value>,
}

pub struct Client {
    process: Child,
    outgoing: Sender<Value>,
    answers: Receiver<Result<Answer>>,
    next_id: u64,
    token_kinds: Vec<String>,
    encoding: Encoding,
}

struct Answer {
    id: u64,
    result: Result<Value, Refusal>,
}

impl Client {
    pub fn start(command: &[String], root: &Url) -> Result<Client> {
        let (program, arguments) = command.split_first().context("no server command")?;
        let mut process = Command::new(program)
            .args(arguments)
            .current_dir(
                root.to_file_path()
                    .map_err(|()| anyhow!("{root} is not a path"))?,
            )
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .with_context(|| format!("could not start the server {program}"))?;
        let stdin = process.stdin.take().expect("stdin is piped");
        let stdout = process.stdout.take().expect("stdout is piped");
        let (outgoing, to_write) = channel();
        let (answered, answers) = channel();
        thread::spawn(move || write_messages(stdin, to_write));
        let replies = outgoing.clone();
        thread::spawn(move || read_messages(stdout, replies, answered));
        let mut client = Client {
            process,
            outgoing,
            answers,
            next_id: 0,
            token_kinds: Vec::new(),
            encoding: Encoding::Utf16,
        };
        client.initialize(root)?;
        Ok(client)
    }

    fn initialize(&mut self, root: &Url) -> Result<()> {
        let answer: Value = self.expect(
            "initialize",
            json!({
                "processId": std::process::id(),
                "rootUri": root,
                "workspaceFolders": [{ "uri": root, "name": "root" }],
                "capabilities": {
                    "general": { "positionEncodings": ["utf-8", "utf-16"] },
                    "textDocument": {
                        "definition": {},
                        "semanticTokens": {
                            "requests": { "full": true },
                            "tokenTypes": [],
                            "tokenModifiers": [],
                            "formats": ["relative"],
                        },
                    },
                },
            }),
        )?;
        let kinds = &answer["capabilities"]["semanticTokensProvider"]["legend"]["tokenTypes"];
        self.token_kinds = Vec::deserialize(kinds)
            .map_err(|_| anyhow!("the server does not support semantic tokens"))?;
        self.encoding = match answer["capabilities"]["positionEncoding"].as_str() {
            Some("utf-8") => Encoding::Utf8,
            Some("utf-16") | None => Encoding::Utf16,
            Some(other) => bail!("the server chose an encoding it was not offered: {other}"),
        };
        self.notify("initialized", json!({}))
    }

    pub fn encoding(&self) -> Encoding {
        self.encoding
    }

    pub fn open(&self, uri: &Url, language: &str, text: &str) -> Result<()> {
        self.notify(
            "textDocument/didOpen",
            json!({ "textDocument": {
                "uri": uri, "languageId": language, "version": 1, "text": text,
            }}),
        )
    }

    pub fn close(&self, uri: &Url) -> Result<()> {
        self.notify(
            "textDocument/didClose",
            json!({ "textDocument": { "uri": uri } }),
        )
    }

    pub fn tokens(&mut self, uri: &Url) -> Result<Vec<Token>> {
        #[derive(Deserialize)]
        struct Tokens {
            data: Vec<i64>,
        }
        let tokens: Option<Tokens> = self.expect(
            "textDocument/semanticTokens/full",
            json!({ "textDocument": { "uri": uri } }),
        )?;
        let tokens = tokens.context("the server has no semantic tokens for the file")?;
        self.decode_tokens(&tokens.data)
    }

    /// Servers may send tokens out of order, so a step can be negative.
    fn decode_tokens(&self, data: &[i64]) -> Result<Vec<Token>> {
        let (mut line, mut character) = (0, 0);
        let mut tokens = Vec::new();
        for token in data.chunks(5) {
            let &[lines, characters, length, kind, _modifiers] = token else {
                bail!("the server sent an incomplete semantic token");
            };
            if lines != 0 {
                line += lines;
                character = 0;
            }
            character += characters;
            let kind = usize::try_from(kind)
                .ok()
                .and_then(|kind| self.token_kinds.get(kind))
                .context("the server sent a token type it did not declare")?;
            tokens.push(Token {
                position: Position {
                    line: line.try_into()?,
                    character: character.try_into()?,
                },
                length: length.try_into()?,
                kind: kind.clone(),
            });
        }
        Ok(tokens)
    }

    pub fn locate(
        &mut self,
        wanted: Wanted,
        uri: &Url,
        position: Position,
    ) -> Result<Result<Vec<Location>, Refusal>> {
        let method = match wanted {
            Wanted::Definition => "textDocument/definition",
            Wanted::Declaration => "textDocument/declaration",
        };
        let answer = self.request(
            method,
            json!({
                "textDocument": { "uri": uri },
                "position": { "line": position.line, "character": position.character },
            }),
        )?;
        match answer {
            Ok(answer) => locations(answer).map(Ok),
            Err(refusal) => Ok(Err(refusal)),
        }
    }

    fn expect<T: DeserializeOwned>(&mut self, method: &str, params: Value) -> Result<T> {
        let result = self
            .request(method, params)?
            .map_err(|refusal| anyhow!("{method} failed: {}", refusal.message))?;
        serde_json::from_value(result).with_context(|| format!("unexpected answer to {method}"))
    }

    fn request(&mut self, method: &str, params: Value) -> Result<Result<Value, Refusal>> {
        self.next_id += 1;
        self.send(json!({
            "jsonrpc": "2.0", "id": self.next_id, "method": method, "params": params,
        }))?;
        loop {
            let answer = match self.answers.recv_timeout(ANSWER_TIMEOUT) {
                Ok(answer) => answer?,
                Err(RecvTimeoutError::Timeout) => bail!("the server did not answer {method}"),
                Err(RecvTimeoutError::Disconnected) => bail!("the server exited during {method}"),
            };
            if answer.id == self.next_id {
                return Ok(answer.result);
            }
        }
    }

    fn notify(&self, method: &str, params: Value) -> Result<()> {
        self.send(json!({ "jsonrpc": "2.0", "method": method, "params": params }))
    }

    fn send(&self, message: Value) -> Result<()> {
        self.outgoing
            .send(message)
            .map_err(|_| anyhow!("the server closed its input"))
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

fn locations(answer: Value) -> Result<Vec<Location>> {
    #[derive(Deserialize)]
    struct Range {
        start: Position,
    }
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum Target {
        #[serde(rename_all = "camelCase")]
        Link {
            target_uri: Url,
            target_selection_range: Range,
        },
        Location {
            uri: Url,
            range: Range,
        },
    }
    #[derive(Deserialize)]
    #[serde(untagged)]
    enum Answer {
        Many(Vec<Target>),
        One(Target),
        Nothing,
    }
    let targets = match serde_json::from_value(answer).context("unexpected definition")? {
        Answer::Many(targets) => targets,
        Answer::One(target) => vec![target],
        Answer::Nothing => Vec::new(),
    };
    Ok(targets
        .into_iter()
        .map(|target| match target {
            Target::Link {
                target_uri: uri,
                target_selection_range: range,
            }
            | Target::Location { uri, range } => Location {
                uri,
                start: range.start,
            },
        })
        .collect())
}

fn write_messages(mut stdin: impl Write, messages: Receiver<Value>) {
    for message in messages {
        let body = message.to_string();
        let written = write!(stdin, "Content-Length: {}\r\n\r\n{body}", body.len())
            .and_then(|()| stdin.flush());
        if written.is_err() {
            return;
        }
    }
}

fn read_messages(stdout: impl Read, replies: Sender<Value>, answered: Sender<Result<Answer>>) {
    let mut stdout = BufReader::new(stdout);
    loop {
        let sent = match read_message(&mut stdout) {
            Ok(None) => return,
            Ok(Some(message)) => receive(message, &replies, &answered),
            Err(error) => {
                let _ = answered.send(Err(error));
                return;
            }
        };
        if sent.is_err() {
            return;
        }
    }
}

fn receive(
    mut message: Value,
    replies: &Sender<Value>,
    answered: &Sender<Result<Answer>>,
) -> Result<()> {
    let is_request = message.get("method").is_some();
    match (is_request, message.get("id").cloned()) {
        (true, Some(id)) => {
            let result = reply_to(&message);
            replies.send(json!({ "jsonrpc": "2.0", "id": id, "result": result }))?;
        }
        (true, None) => {}
        (false, id) => {
            let id = id
                .and_then(|id| id.as_u64())
                .context("an answer without our id")?;
            let result = match message.get_mut("error") {
                Some(error) => Err(Refusal::deserialize(error.take())?),
                None => Ok(message["result"].take()),
            };
            answered.send(Ok(Answer { id, result }))?;
        }
    }
    Ok(())
}

/// Every setting is left at its default, and everything else is acknowledged.
fn reply_to(request: &Value) -> Value {
    match request["params"]["items"].as_array() {
        Some(settings) => settings.iter().map(|_| Value::Null).collect(),
        None => Value::Null,
    }
}

fn read_message(stdout: &mut impl BufRead) -> Result<Option<Value>> {
    let mut length = None;
    loop {
        let mut line = String::new();
        if stdout.read_line(&mut line)? == 0 {
            return Ok(None);
        }
        let line = line.trim_end();
        if line.is_empty() {
            break;
        }
        if let Some((name, value)) = line.split_once(':')
            && name.eq_ignore_ascii_case("content-length")
        {
            length = Some(value.trim().parse()?);
        }
    }
    let mut body = vec![0; length.context("a message without a Content-Length")?];
    stdout.read_exact(&mut body)?;
    Ok(Some(serde_json::from_slice(&body)?))
}
