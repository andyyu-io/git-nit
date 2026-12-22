use std::io::{self, BufReader, Read, Write};
use std::process::{Child, Command, Stdio};
use std::sync::mpsc::{Receiver, RecvTimeoutError, Sender, channel};
use std::thread;
use std::time::Duration;

use anyhow::{Context, Result, anyhow, bail};
use lsp_server::{Message, RequestId, Response, ResponseError};
use lsp_types::notification::{
    DidCloseTextDocument, DidOpenTextDocument, Initialized, Notification,
};
use lsp_types::request::{Initialize, Request, WorkspaceConfiguration};
use lsp_types::{
    ClientCapabilities, ConfigurationParams, DidCloseTextDocumentParams, DidOpenTextDocumentParams,
    GeneralClientCapabilities, GotoDefinitionParams, GotoDefinitionResponse, InitializeParams,
    InitializedParams, Location, Position, PositionEncodingKind, SemanticTokenType,
    SemanticTokensClientCapabilities, SemanticTokensClientCapabilitiesRequests,
    SemanticTokensFullOptions, SemanticTokensParams, SemanticTokensServerCapabilities,
    TextDocumentClientCapabilities, TextDocumentIdentifier, TextDocumentItem,
    TextDocumentPositionParams, TokenFormat, Uri, WorkspaceFolder,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use url::Url;

const ANSWER_TIMEOUT: Duration = Duration::from_secs(120);

/// What a column counts.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Encoding {
    Utf8,
    Utf16,
}

#[derive(Debug)]
pub struct Token {
    pub position: Position,
    pub length: u32,
    pub kind: SemanticTokenType,
}

/// `SemanticTokensFullRequest` with signed numbers: ocamllsp sends some tokens out of order, so
/// the step to them is negative, which lsp_types refuses.
enum SignedSemanticTokens {}

impl Request for SignedSemanticTokens {
    type Params = SemanticTokensParams;
    type Result = Option<SignedTokens>;
    const METHOD: &'static str = lsp_types::request::SemanticTokensFullRequest::METHOD;
}

#[derive(Serialize, Deserialize)]
struct SignedTokens {
    data: Vec<i64>,
}

pub struct Client {
    process: Child,
    outgoing: Sender<Message>,
    responses: Receiver<io::Result<Response>>,
    last_id: i32,
    token_kinds: Vec<SemanticTokenType>,
    encoding: Encoding,
}

impl Client {
    pub fn start(command: &[String], root: &Url) -> Result<Client> {
        let (program, arguments) = command.split_first().context("no server command")?;
        let directory = root
            .to_file_path()
            .map_err(|()| anyhow!("{root} is not a path"))?;
        let mut process = Command::new(program)
            .args(arguments)
            .current_dir(directory)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .with_context(|| format!("could not start the server {program}"))?;
        let stdin = process.stdin.take().expect("stdin is piped");
        let stdout = process.stdout.take().expect("stdout is piped");
        let (outgoing, to_write) = channel();
        let (responded, responses) = channel();
        thread::spawn(move || write_messages(stdin, to_write));
        let replies = outgoing.clone();
        thread::spawn(move || read_messages(stdout, replies, responded));
        let mut client = Client {
            process,
            outgoing,
            responses,
            last_id: 0,
            token_kinds: Vec::new(),
            encoding: Encoding::Utf16,
        };
        client.initialize(root)?;
        Ok(client)
    }

    fn initialize(&mut self, root: &Url) -> Result<()> {
        let capabilities = self
            .expect::<Initialize>(InitializeParams {
                process_id: Some(std::process::id()),
                workspace_folders: Some(vec![WorkspaceFolder {
                    uri: root.as_str().parse()?,
                    name: "root".into(),
                }]),
                capabilities: our_capabilities(),
                ..Default::default()
            })?
            .capabilities;
        let options = match capabilities.semantic_tokens_provider {
            Some(SemanticTokensServerCapabilities::SemanticTokensOptions(options)) => options,
            Some(SemanticTokensServerCapabilities::SemanticTokensRegistrationOptions(options)) => {
                options.semantic_tokens_options
            }
            None => bail!("the server does not support semantic tokens"),
        };
        self.token_kinds = options.legend.token_types;
        self.encoding = match capabilities.position_encoding {
            Some(chosen) if chosen == PositionEncodingKind::UTF8 => Encoding::Utf8,
            Some(chosen) if chosen == PositionEncodingKind::UTF16 => Encoding::Utf16,
            None => Encoding::Utf16,
            Some(other) => bail!("the server chose an encoding it was not offered: {other:?}"),
        };
        self.notify::<Initialized>(InitializedParams {})
    }

    pub fn encoding(&self) -> Encoding {
        self.encoding
    }

    pub fn open(&self, uri: &Uri, language: &str, text: &str) -> Result<()> {
        self.notify::<DidOpenTextDocument>(DidOpenTextDocumentParams {
            text_document: TextDocumentItem::new(uri.clone(), language.into(), 1, text.into()),
        })
    }

    pub fn close(&self, uri: &Uri) -> Result<()> {
        self.notify::<DidCloseTextDocument>(DidCloseTextDocumentParams {
            text_document: TextDocumentIdentifier::new(uri.clone()),
        })
    }

    pub fn tokens(&mut self, uri: &Uri) -> Result<Vec<Token>> {
        let tokens = self
            .expect::<SignedSemanticTokens>(SemanticTokensParams {
                text_document: TextDocumentIdentifier::new(uri.clone()),
                work_done_progress_params: Default::default(),
                partial_result_params: Default::default(),
            })?
            .context("the server has no semantic tokens for the file")?;
        self.decode_tokens(&tokens.data)
    }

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
                position: Position::new(line.try_into()?, character.try_into()?),
                length: length.try_into()?,
                kind: kind.clone(),
            });
        }
        Ok(tokens)
    }

    /// Asks `R`, such as `GotoDefinition`, about the name at a position. The inner error is the
    /// server's answer that it has none.
    pub fn locate<R>(
        &mut self,
        uri: &Uri,
        position: Position,
    ) -> Result<Result<Vec<Location>, ResponseError>>
    where
        R: Request<Params = GotoDefinitionParams, Result = Option<GotoDefinitionResponse>>,
    {
        let answer = self.request::<R>(GotoDefinitionParams {
            text_document_position_params: TextDocumentPositionParams::new(
                TextDocumentIdentifier::new(uri.clone()),
                position,
            ),
            work_done_progress_params: Default::default(),
            partial_result_params: Default::default(),
        })?;
        Ok(answer.map(locations))
    }

    fn expect<R: Request>(&mut self, params: R::Params) -> Result<R::Result> {
        self.request::<R>(params)?
            .map_err(|error| anyhow!("{} failed: {}", R::METHOD, error.message))
    }

    fn request<R: Request>(
        &mut self,
        params: R::Params,
    ) -> Result<Result<R::Result, ResponseError>> {
        self.last_id += 1;
        let id = RequestId::from(self.last_id);
        let method = R::METHOD;
        self.send(lsp_server::Request::new(id.clone(), method.into(), params))?;
        loop {
            let response = match self.responses.recv_timeout(ANSWER_TIMEOUT) {
                Ok(response) => response?,
                Err(RecvTimeoutError::Timeout) => bail!("the server did not answer {method}"),
                Err(RecvTimeoutError::Disconnected) => bail!("the server exited during {method}"),
            };
            if response.id == id {
                return match response.response_result {
                    Ok(result) => serde_json::from_value(result)
                        .map(Ok)
                        .with_context(|| format!("unexpected answer to {method}")),
                    Err(error) => Ok(Err(error)),
                };
            }
        }
    }

    fn notify<N: Notification>(&self, params: N::Params) -> Result<()> {
        self.send(lsp_server::Notification::new(N::METHOD.into(), params))
    }

    fn send(&self, message: impl Into<Message>) -> Result<()> {
        self.outgoing
            .send(message.into())
            .map_err(|_| anyhow!("the server closed its input"))
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        let _ = self.process.kill();
        let _ = self.process.wait();
    }
}

fn our_capabilities() -> ClientCapabilities {
    ClientCapabilities {
        general: Some(GeneralClientCapabilities {
            position_encodings: Some(vec![
                PositionEncodingKind::UTF8,
                PositionEncodingKind::UTF16,
            ]),
            ..Default::default()
        }),
        text_document: Some(TextDocumentClientCapabilities {
            definition: Some(Default::default()),
            declaration: Some(Default::default()),
            semantic_tokens: Some(SemanticTokensClientCapabilities {
                requests: SemanticTokensClientCapabilitiesRequests {
                    range: None,
                    full: Some(SemanticTokensFullOptions::Bool(true)),
                },
                formats: vec![TokenFormat::RELATIVE],
                ..Default::default()
            }),
            ..Default::default()
        }),
        ..Default::default()
    }
}

fn locations(answer: Option<GotoDefinitionResponse>) -> Vec<Location> {
    match answer {
        None => Vec::new(),
        Some(GotoDefinitionResponse::Scalar(location)) => vec![location],
        Some(GotoDefinitionResponse::Array(locations)) => locations,
        Some(GotoDefinitionResponse::Link(links)) => links
            .into_iter()
            .map(|link| Location::new(link.target_uri, link.target_selection_range))
            .collect(),
    }
}

fn write_messages(mut stdin: impl Write, messages: Receiver<Message>) {
    for message in messages {
        if message.write(&mut stdin).is_err() {
            return;
        }
    }
}

fn read_messages(
    stdout: impl Read,
    replies: Sender<Message>,
    responded: Sender<io::Result<Response>>,
) {
    let mut stdout = BufReader::new(stdout);
    loop {
        let delivered = match Message::read(&mut stdout) {
            Ok(None) => return,
            Ok(Some(Message::Notification(_))) => true,
            Ok(Some(Message::Request(request))) => replies.send(reply_to(request).into()).is_ok(),
            Ok(Some(Message::Response(response))) => responded.send(Ok(response)).is_ok(),
            Err(error) => {
                let _ = responded.send(Err(error));
                return;
            }
        };
        if !delivered {
            return;
        }
    }
}

/// Every setting is left at its default, and everything else is acknowledged.
fn reply_to(request: lsp_server::Request) -> Response {
    let id = request.id.clone();
    match request.extract::<ConfigurationParams>(WorkspaceConfiguration::METHOD) {
        Ok((id, settings)) => Response::new_ok(id, vec![Value::Null; settings.items.len()]),
        Err(_) => Response::new_ok(id, Value::Null),
    }
}
