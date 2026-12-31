open Model

module Log =
  (val Logging.source "git-nit.lsp" ~doc:"The language server being asked")

let program_field = Logging.string "program" ~doc:"The language server."
let line_field = Logging.string "line" ~doc:"A line it wrote to stderr."

type diagnostic = { position : Code_index.position; message : string }

(* What the server has said is wrong with a file, once it has said anything. *)
type file =
  | Open of diagnostic list option
  | Closing
  | Closed of diagnostic list

type t = {
  program : string;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
  incoming : Eio.Buf_read.t;
  outgoing : Jsonrpc.Packet.t Eio.Stream.t;
  mutable last_id : int;
  mutable token_types : string array;
  files : (Path.t, file) Hashtbl.t;
}

let answer_seconds = 120.
let diagnostics_seconds = 5.

let failed program problem =
  Error.fail (Language_server_failed (program, problem))

module Wire =
  Lsp.Io.Make
    (struct
      type 'a t = 'a

      let return x = x
      let raise = raise

      module O = struct
        let ( let+ ) x f = f x
        let ( let* ) x f = f x
      end
    end)
    (struct
      type input = Eio.Buf_read.t
      type output = Eio_unix.sink_ty Eio.Resource.t

      let read_line input =
        if Eio.Buf_read.at_end_of_input input then None
        else Some (Eio.Buf_read.line input)

      let read_exactly input n =
        match Eio.Buf_read.take n input with
        | text -> Some text
        | exception End_of_file -> None

      let write output parts =
        Eio.Flow.copy_string (String.concat "" parts) output
    end)

(* Sending never waits for the server, which may itself be waiting for us to
   read. A server that has gone is noticed when reading its answer. *)
let rec write_packets sink outgoing =
  match Wire.write sink (Eio.Stream.take outgoing) with
  | () -> write_packets sink outgoing
  | exception Eio.Io _ -> `Stop_daemon

(* Reads everything, or a server that writes a lot would stop at a full pipe. *)
let rec log_stderr program source =
  match Eio.Buf_read.line source with
  | line ->
      Log.debug (fun m ->
          m "the language server wrote to stderr"
            [ program_field program; line_field line ]);
      log_stderr program source
  | exception End_of_file -> `Stop_daemon

let send t packet = Eio.Stream.add t.outgoing packet

let notify t notification =
  send t (Notification (Lsp.Client_notification.to_jsonrpc notification))

(* Every setting is left at its default, and everything else is acknowledged. *)
let reply t (request : Jsonrpc.Request.t) =
  let result =
    match Lsp.Server_request.of_jsonrpc request with
    | Ok (E (WorkspaceConfiguration { items })) ->
        `List (List.map (fun _ -> `Null) items)
    | Ok (E _) | Error _ -> `Null
  in
  send t (Response (Jsonrpc.Response.ok request.id result))

(* What [read] makes of the server's words, which the libraries refuse with
   several exceptions. *)
let understand t read =
  let unexpected reason = failed t.program (Unexpected_answer reason) in
  match read () with
  | answer -> answer
  | exception
      ( Jsonrpc.Json.Of_json (reason, _)
      | Lsp.Io.Error reason
      | Yojson.Json_error reason ) ->
      unexpected reason
  | exception Ppx_yojson_conv_lib.Yojson_conv.Of_yojson_error (reason, _) ->
      unexpected (Printexc.to_string reason)

let read_packet t =
  match understand t (fun () -> Wire.read t.incoming) with
  | Some packet -> packet
  | None | (exception (End_of_file | Eio.Io _)) -> failed t.program Exited

let uri path = Lsp.Uri.of_path (Path.to_string path)
let document path = Lsp.Types.TextDocumentIdentifier.create ~uri:(uri path)

let send_close t path =
  notify t (TextDocumentDidClose { textDocument = document path })

let error_of (diagnostic : Lsp.Types.Diagnostic.t) =
  match diagnostic.severity with
  | Some Error ->
      let { line; character } : Lsp.Types.Position.t = diagnostic.range.start in
      let message =
        match diagnostic.message with
        | `String text -> text
        | `MarkupContent { value; _ } -> value
      in
      Some { position = { line; byte = character }; message }
  | Some (Warning | Information | Hint) | None -> None

(* Closing a file has the server publish that nothing is wrong with it, so only
   what it says before that counts. *)
let diagnosed t (params : Lsp.Types.PublishDiagnosticsParams.t) =
  let path = Path.of_string (Lsp.Uri.to_path params.uri) in
  let errors = List.filter_map error_of params.diagnostics in
  match Hashtbl.find_opt t.files path with
  | Some (Open _) -> Hashtbl.replace t.files path (Open (Some errors))
  | Some Closing ->
      Hashtbl.replace t.files path (Closed errors);
      send_close t path
  | Some (Closed _) | None -> ()

let notified t notification =
  match
    understand t @@ fun () -> Lsp.Server_notification.of_jsonrpc notification
  with
  | Ok (PublishDiagnostics params) -> diagnosed t params
  | Ok _ | Error _ -> ()

let rec response t id : (Jsonrpc.Json.t, Jsonrpc.Response.Error.t) result =
  match read_packet t with
  | Response response when Jsonrpc.Id.equal response.id id -> response.result
  | Request request ->
      reply t request;
      response t id
  | Notification notification ->
      notified t notification;
      response t id
  | Response _ | Batch_response _ | Batch_call _ -> response t id

let request : type answer.
    t ->
    answer Lsp.Client_request.t ->
    (answer, Jsonrpc.Response.Error.t) result =
 fun t request ->
  t.last_id <- t.last_id + 1;
  let id = `Int t.last_id in
  send t (Request (Lsp.Client_request.to_jsonrpc_request request ~id));
  let answer =
    match
      Eio.Time.with_timeout_exn t.clock answer_seconds (fun () -> response t id)
    with
    | answer -> answer
    | exception Eio.Time.Timeout -> failed t.program No_answer
  in
  understand t @@ fun () ->
  Result.map (Lsp.Client_request.response_of_json request) answer

let demand t asked =
  match request t asked with
  | Ok answer -> answer
  | Error refusal -> failed t.program (Refused refusal.message)

(* Every type in the protocol: a server may leave out the tokens whose type isn't
   here. *)
let token_types =
  [
    "namespace";
    "type";
    "class";
    "enum";
    "interface";
    "struct";
    "typeParameter";
    "parameter";
    "variable";
    "property";
    "enumMember";
    "event";
    "function";
    "method";
    "macro";
    "keyword";
    "modifier";
    "comment";
    "string";
    "number";
    "regexp";
    "operator";
    "decorator";
  ]

let capabilities =
  let open Lsp.Types in
  ClientCapabilities.create
    ~general:(GeneralClientCapabilities.create ~positionEncodings:[ UTF8 ] ())
    ~textDocument:
      (TextDocumentClientCapabilities.create
         ~definition:(DefinitionClientCapabilities.create ())
         ~declaration:(DeclarationClientCapabilities.create ())
         ~hover:(HoverClientCapabilities.create ~contentFormat:[ Markdown ] ())
         ~publishDiagnostics:(PublishDiagnosticsClientCapabilities.create ())
         ~semanticTokens:
           (SemanticTokensClientCapabilities.create ~formats:[ Relative ]
              ~requests:
                (SemanticTokensClientCapabilities.create_requests
                   ~full:(`Bool true) ())
              ~tokenModifiers:[] ~tokenTypes:token_types ())
         ())
    ()

let initialize t ~root =
  let open Lsp.Types in
  let folder =
    WorkspaceFolder.create ~name:(Path.to_string root) ~uri:(uri root)
  in
  let { InitializeResult.capabilities = server; _ } =
    demand t
      (Initialize
         (InitializeParams.create ~capabilities ~processId:(Unix.getpid ())
            ~rootUri:(uri root) ~workspaceFolders:(Some [ folder ]) ()))
  in
  (match server.positionEncoding with
  | Some UTF8 -> ()
  | Some (UTF16 | UTF32 | Other _) | None -> failed t.program No_utf8_positions);
  (match server.semanticTokensProvider with
  | Some
      ( `SemanticTokensOptions { legend; _ }
      | `SemanticTokensRegistrationOptions { legend; _ } ) ->
      t.token_types <- Array.of_list legend.tokenTypes
  | None -> failed t.program No_semantic_tokens);
  notify t Initialized

let start ~sw proc ~clock ~command ~root =
  let program = List.hd command in
  let in_r, in_w = Eio_unix.pipe sw in
  let out_r, out_w = Eio_unix.pipe sw in
  let err_r, err_w = Eio_unix.pipe sw in
  (match
     Eio.Process.spawn ~sw proc ~stdin:in_r ~stdout:out_w ~stderr:err_w command
   with
  | (_ : _ Eio.Process.t) -> ()
  | exception (Eio.Io (Eio.Process.E _, _) as reason) ->
      failed program (Not_started reason));
  Eio.Flow.close in_r;
  Eio.Flow.close out_w;
  Eio.Flow.close err_w;
  Log.debug (fun m -> m "started the language server" [ program_field program ]);
  let outgoing = Eio.Stream.create max_int in
  Eio.Fiber.fork_daemon ~sw (fun () -> write_packets in_w outgoing);
  Eio.Fiber.fork_daemon ~sw (fun () ->
      log_stderr program (Eio.Buf_read.of_flow ~max_size:max_int err_r));
  let t =
    {
      program;
      clock;
      incoming = Eio.Buf_read.of_flow ~max_size:max_int out_r;
      outgoing;
      last_id = 0;
      token_types = [||];
      files = Hashtbl.create 64;
    }
  in
  let elapsed = Logging.stopwatch () in
  initialize t ~root;
  Log.debug (fun m ->
      m "the language server is ready"
        [ program_field program; Logging.duration (elapsed ()) ]);
  t

let open_file t ~path ~language text =
  Hashtbl.replace t.files path (Open None);
  notify t
    (TextDocumentDidOpen
       {
         textDocument =
           Lsp.Types.TextDocumentItem.create ~languageId:language ~text
             ~uri:(uri path) ~version:1;
       })

let close_file t ~path =
  match Hashtbl.find_opt t.files path with
  | Some (Open (Some errors)) ->
      Hashtbl.replace t.files path (Closed errors);
      send_close t path
  | Some (Open None) -> Hashtbl.replace t.files path Closing
  | Some (Closing | Closed _) | None -> ()

let is_closing t =
  Hashtbl.to_seq_values t.files
  |> Seq.exists @@ function Closing -> true | Open _ | Closed _ -> false

let rec await_closed t =
  if is_closing t then begin
    (match read_packet t with
    | Notification notification -> notified t notification
    | Request request -> reply t request
    | Response _ | Batch_response _ | Batch_call _ -> ());
    await_closed t
  end

let errors t =
  (match
     Eio.Time.with_timeout_exn t.clock diagnostics_seconds (fun () ->
         await_closed t)
   with
  | () -> ()
  | exception Eio.Time.Timeout ->
      Log.debug (fun m ->
          m "the language server didn't say what is wrong with every file"
            [ program_field t.program ]));
  Hashtbl.to_seq t.files |> List.of_seq
  |> List.concat_map @@ fun (path, file) ->
     match file with
     | Closed errors -> List.map (fun error -> (path, error)) errors
     | Open _ | Closing -> []

type token = { position : Code_index.position; length : int; kind : string }

(* Each token is five numbers, its position a step from the one before. ocamllsp
   sends some out of order, so a step can be negative. *)
let decode_tokens t data =
  let unexpected () =
    failed t.program (Unexpected_answer "a malformed semantic token")
  in
  if Array.length data mod 5 <> 0 then unexpected ();
  let previous : Code_index.position ref =
    ref { Code_index.line = 0; byte = 0 }
  in
  List.init (Array.length data / 5) @@ fun i ->
  let number n = data.((5 * i) + n) in
  let position : Code_index.position =
    match number 0 with
    | 0 -> { !previous with byte = !previous.byte + number 1 }
    | lines -> { line = !previous.line + lines; byte = number 1 }
  in
  let kind = number 3 in
  if
    position.line < 0 || position.byte < 0
    || number 2 < 0
    || kind < 0
    || kind >= Array.length t.token_types
  then unexpected ();
  previous := position;
  { position; length = number 2; kind = t.token_types.(kind) }

let tokens t ~path =
  match
    demand t
      (SemanticTokensFull
         (Lsp.Types.SemanticTokensParams.create ~textDocument:(document path) ()))
  with
  | Some { data; _ } -> decode_tokens t data
  | None -> failed t.program No_semantic_tokens

type wanted = Definition | Declaration
type location = { path : Path.t; position : Code_index.position }

let location uri (range : Lsp.Types.Range.t) =
  {
    path = Path.of_string (Lsp.Uri.to_path uri);
    position = { line = range.start.line; byte = range.start.character };
  }

let locations : Lsp.Types.Locations.t option -> location list = function
  | None -> []
  | Some (`Location found) ->
      List.map (fun (l : Lsp.Types.Location.t) -> location l.uri l.range) found
  | Some (`LocationLink found) ->
      found
      |> List.map @@ fun (l : Lsp.Types.LocationLink.t) ->
         location l.targetUri l.targetSelectionRange

let marked ({ value; language } : Lsp.Types.MarkedString.t) =
  match language with
  | None -> value
  | Some language -> Format.asprintf "```%s@\n%s@\n```" language value

let hover_text ({ contents; _ } : Lsp.Types.Hover.t) =
  let text =
    match contents with
    | `MarkupContent { value; _ } -> value
    | `MarkedString text -> marked text
    | `List texts -> texts |> List.map marked |> String.concat "\n\n"
  in
  if String.trim text = "" then None else Some text

let hover t ~path (at : Code_index.position) =
  let position = Lsp.Types.Position.create ~line:at.line ~character:at.byte in
  request t
    (TextDocumentHover
       (Lsp.Types.HoverParams.create ~position ~textDocument:(document path) ()))
  |> Result.map (fun answer -> Option.bind answer hover_text)

let locate t wanted ~path (at : Code_index.position) =
  let position = Lsp.Types.Position.create ~line:at.line ~character:at.byte in
  let textDocument = document path in
  let answer =
    match wanted with
    | Definition ->
        request t
          (TextDocumentDefinition
             (Lsp.Types.DefinitionParams.create ~position ~textDocument ()))
    | Declaration ->
        request t
          (TextDocumentDeclaration
             (Lsp.Types.TextDocumentPositionParams.create ~position
                ~textDocument))
  in
  Result.map locations answer
