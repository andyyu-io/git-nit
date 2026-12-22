open Indexer.Code_index
module Paths = Map.Make (String)

let tool = "lsp2scip"

(* The bits of [Occurrence.symbol_roles], which the generated type doesn't
   number. *)
let definition_role = 0x1l
let forward_definition_role = 0x40l

let symbol { path; position = { line; byte } } =
  let escaped = String.concat "``" (String.split_on_char '`' path) in
  Format.asprintf "%s . . . `%s`/`%d:%d`." tool escaped line byte

let range { line; byte } length =
  List.map Int32.of_int [ line; byte; byte + length ]

let defining ({ at; name } : definition) =
  let length = Option.fold name ~none:0 ~some:String.length in
  Scip.make_occurrence ~range:(range at.position length) ~symbol:(symbol at)
    ~symbol_roles:definition_role ()

let referring ({ at; length; kind; definition } : reference) =
  let symbol_roles =
    match kind with Use -> None | Declaration -> Some forward_definition_role
  in
  Scip.make_occurrence ~range:(range at.position length)
    ~symbol:(symbol definition) ?symbol_roles ()

let information ({ at; name } : definition) =
  Scip.make_symbol_information ~symbol:(symbol at) ?display_name:name ()

let in_order (a : Scip.occurrence) (b : Scip.occurrence) =
  match List.compare Int32.compare a.range b.range with
  | 0 -> String.compare a.symbol b.symbol
  | order -> order

let by_path path items =
  List.fold_left
    (fun paths item -> Paths.add_to_list (path item) item paths)
    Paths.empty (List.rev items)

let at_path path items = Option.value (Paths.find_opt path items) ~default:[]

let documents { files; definitions; references } =
  let definitions = by_path (fun (d : definition) -> d.at.path) definitions in
  let references = by_path (fun (r : reference) -> r.at.path) references in
  List.map
    (fun { path; language } ->
      let defined = at_path path definitions in
      let occurrences =
        List.map defining defined @ List.map referring (at_path path references)
      in
      Scip.make_document ~language ~relative_path:path
        ~occurrences:(List.sort in_order occurrences)
        ~symbols:(List.map information defined)
        ~position_encoding:Utf8_code_unit_offset_from_line_start ())
    files

let metadata ~version ~root =
  let directory = Lsp.Uri.of_path (Format.asprintf "%s/" root) in
  Scip.make_metadata
    ~tool_info:(Scip.make_tool_info ~name:tool ~version ())
    ~project_root:(Lsp.Uri.to_string directory)
    ~text_document_encoding:Utf8 ()

let make ~version ~root index =
  Scip.make_index ~metadata:(metadata ~version ~root)
    ~documents:(documents index) ()
