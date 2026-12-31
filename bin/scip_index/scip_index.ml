open Model.Types
open Indexer.Code_index
module Paths = Map.Make (Path)
module Log = (val Logging.source "scip-index" ~doc:"Writing SCIP indexes")

let output_field = Logging.path "output" ~doc:"The file written."
let bytes_field = Logging.int "bytes" ~doc:"The file's size."

let symbol ~tool { path; position = { line; byte } } =
  let escaped =
    Path.to_string path |> String.split_on_char '`' |> String.concat "``"
  in
  Format.asprintf "%s . . . `%s`/`%d:%d`." tool escaped line byte

let range { line; byte } length =
  List.map Int32.of_int [ line; byte; byte + length ]

let defining ~tool ({ at; name; documentation = _ } : definition) =
  let length = Option.fold name ~none:0 ~some:String.length in
  Scip_proto.make_occurrence ~range:(range at.position length)
    ~symbol:(symbol ~tool at)
    ~symbol_roles:(Scip.role_bits Definition)
    ()

let referring ~tool ({ at; length; kind; definition } : reference) =
  let role : Symbol_role.t =
    match kind with Use -> Reference | Declaration -> Declaration
  in
  Scip_proto.make_occurrence ~range:(range at.position length)
    ~symbol:(symbol ~tool definition) ~symbol_roles:(Scip.role_bits role) ()

let erroneous ({ at; message } : error) =
  Scip_proto.make_occurrence ~range:(range at.position 0)
    ~diagnostics:[ Scip_proto.make_diagnostic ~severity:Error ~message () ]
    ()

let information ~tool ({ at; name; documentation } : definition) =
  Scip_proto.make_symbol_information ~symbol:(symbol ~tool at)
    ?display_name:name
    ~documentation:(Option.to_list documentation)
    ()

let in_order (a : Scip_proto.occurrence) (b : Scip_proto.occurrence) =
  match List.compare Int32.compare a.range b.range with
  | 0 -> String.compare a.symbol b.symbol
  | order -> order

let by_path path items =
  List.rev items
  |> List.fold ~init:Paths.empty @@ fun paths item ->
     Paths.add_to_list (path item) item paths

let at_path path items = Paths.find_opt path items |> Option.value ~default:[]

let documents ~tool { files; definitions; references; errors } =
  let definitions = by_path (fun (d : definition) -> d.at.path) definitions in
  let references = by_path (fun (r : reference) -> r.at.path) references in
  let errors = by_path (fun (e : error) -> e.at.path) errors in
  files
  |> List.map @@ fun { path; language } ->
     let defined = at_path path definitions in
     let occurrences =
       List.map (defining ~tool) defined
       @ List.map (referring ~tool) (at_path path references)
       @ List.map erroneous (at_path path errors)
     in
     Scip_proto.make_document ~language ~relative_path:(Path.to_string path)
       ~occurrences:(List.sort in_order occurrences)
       ~symbols:(List.map (information ~tool) defined)
       ~position_encoding:Utf8_code_unit_offset_from_line_start ()

let metadata ~tool ~version ~root =
  let directory = Lsp.Uri.of_path (Format.asprintf "%a/" Path.pp root) in
  Scip_proto.make_metadata
    ~tool_info:(Scip_proto.make_tool_info ~name:tool ~version ())
    ~project_root:(Lsp.Uri.to_string directory)
    ~text_document_encoding:Utf8 ()

let make ~tool ~version ~root index =
  Scip_proto.make_index
    ~metadata:(metadata ~tool ~version ~root)
    ~documents:(documents ~tool index) ()

let encode index =
  let encoder = Pbrt.Encoder.create () in
  Scip_proto.encode_pb_index index encoder;
  Pbrt.Encoder.to_string encoder

exception Unwritable of Path.t * Eio.Exn.err

let write_file fs path text =
  try Fs.write fs path text
  with Eio.Io (reason, _) -> raise (Unwritable (path, reason))

let write fs output ~tool ~version ~root index =
  let elapsed = Logging.stopwatch () in
  let encoded = make ~tool ~version ~root index |> encode in
  write_file fs output encoded;
  Log.info @@ fun m ->
  m "wrote the index"
    [
      output_field output;
      bytes_field (String.length encoded);
      Logging.duration (elapsed ());
    ]
