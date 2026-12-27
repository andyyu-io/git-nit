open Model
open Types

type symbol = Global of string | Local of string

type occurrence = {
  line : Line.t;
  start_character : Col.t;
  end_character : Col.t;
  symbol : symbol;
  role : Symbol_role.t;
}

type relationship = {
  symbol : symbol;
  relation : Symbol_relation.t;
  other : symbol;
}

type description = { symbol : symbol; docs : symbol_docs }

type document = {
  path : Path.t;
  occurrences : occurrence list;
  relationships : relationship list;
  descriptions : description list;
  error : string option;
}

(* The bits of an occurrence's [symbol_roles] for the first two, which the
   schema doesn't number for the generated type. An occurrence may have others,
   such as for a test. *)
let definition_bit = 0x1l
let declaration_bit = 0x40l

let role_bits : Symbol_role.t -> int32 = function
  | Definition -> definition_bit
  | Declaration -> declaration_bit
  | Reference -> 0l

let role_of_bits bits : Symbol_role.t =
  let has bit = not (Int32.equal (Int32.logand bits bit) 0l) in
  if has definition_bit then Definition
  else if has declaration_bit then Declaration
  else Reference

exception Invalid of Error.scip_problem

let decode bytes =
  match Pbrt.Decoder.of_string bytes |> Scip_proto.decode_pb_index with
  | index -> index
  | exception ((Pbrt.Decoder.Failure _ | Invalid_argument _) as e) ->
      raise (Invalid (Not_scip e))

(* The index's root, from the repository's. *)
let directory ~root (index : Scip_proto.index) =
  let uri = match index.metadata with Some m -> m.project_root | None -> "" in
  let outside = Invalid (Outside_repository uri) in
  let path =
    Uri.of_string uri |> Uri.path |> Uri.pct_decode |> Path.of_string
  in
  let found = if Path.is_absolute path then Fs.canonicalize path else None in
  match Option.bind found (Path.strip_prefix ~prefix:root) with
  | Some directory -> directory
  | None -> raise outside

let encoding (document : Scip_proto.document) : Position_encoding.t =
  match document.position_encoding with
  | Utf8_code_unit_offset_from_line_start -> Utf8
  | Utf16_code_unit_offset_from_line_start | Unspecified_position_encoding ->
      Utf16
  | Utf32_code_unit_offset_from_line_start -> Utf32

(* [None] if it is malformed. *)
let range (occurrence : Scip_proto.occurrence) : code_range option =
  let range line character end_line end_character : code_range option =
    let position line character : code_position option =
      match
        ( Line.of_zero_based (Int32.to_int line),
          Col.of_zero_based (Int32.to_int character) )
      with
      | Some line, Some character -> Some { line; character }
      | None, _ | _, None -> None
    in
    match (position line character, position end_line end_character) with
    | Some start, Some end_ -> Some { start; end_ }
    | None, _ | _, None -> None
  in
  match (occurrence.typed_range, occurrence.range) with
  | Some (Single_line_range r), _ ->
      range r.line r.start_character r.line r.end_character
  | Some (Multi_line_range r), _ ->
      range r.start_line r.start_character r.end_line r.end_character
  | None, [ line; start; end_ ] -> range line start line end_
  | None, [ line; start; end_line; end_ ] -> range line start end_line end_
  | None, _ -> None

let symbol name : symbol =
  if String.starts_with ~prefix:"local " name then Local name else Global name

(* A position in a document counted in one encoding, in UTF-16. *)
let in_utf16 encoding ~document lines (position : code_position) =
  match
    Position_encoding.convert ~from:encoding ~to_:Utf16 (Lazy.force lines)
      position
  with
  | Some position -> position
  | None -> raise (Invalid (Outside_document (document, position.line)))

let occurrences ~load path (document : Scip_proto.document) =
  let relative_path = Path.of_string document.relative_path in
  let position =
    match encoding document with
    | Utf16 -> Fun.id
    | (Utf8 | Utf32) as encoding ->
        let lines =
          lazy (load path |> String.split_on_char '\n' |> Array.of_list)
        in
        in_utf16 encoding ~document:relative_path lines
  in
  let occurrence (o : Scip_proto.occurrence) : occurrence option =
    match (o.symbol, range o) with
    | "", _ -> None
    | _, None -> raise (Invalid (Malformed_range relative_path))
    | _, Some { start; end_ } when not (Line.equal start.line end_.line) -> None
    | name, Some { start; end_ } ->
        Some
          {
            line = start.line;
            start_character = (position start).character;
            end_character = (position end_).character;
            symbol = symbol name;
            role = role_of_bits o.symbol_roles;
          }
  in
  document.occurrences |> List.filter_map occurrence |> List.sort_uniq compare

let relations (r : Scip_proto.relationship) : Symbol_relation.t list =
  [
    (Symbol_relation.Implements, r.is_implementation);
    (Referenced_with, r.is_reference);
    (Defined_by, r.is_definition);
    (Has_type, r.is_type_definition);
  ]
  |> List.filter_map @@ fun (relation, holds) ->
     if holds then Some relation else None

let relationships (document : Scip_proto.document) =
  let of_symbol (s : Scip_proto.symbol_information) =
    s.relationships
    |> List.concat_map @@ fun (r : Scip_proto.relationship) ->
       relations r
       |> List.map @@ fun relation : relationship ->
          { symbol = symbol s.symbol; relation; other = symbol r.symbol }
  in
  document.symbols |> List.concat_map of_symbol |> List.sort_uniq compare

let signature (s : Scip_proto.symbol_information) : signature option =
  match s.signature_documentation with
  | None | Some { text = ""; _ } -> None
  | Some { language; text; _ } -> Some { language; text }

let documentation (s : Scip_proto.symbol_information) =
  match List.filter (fun part -> String.trim part <> "") s.documentation with
  | [] -> None
  | parts -> Some (String.concat "\n\n" parts)

let descriptions (document : Scip_proto.document) =
  document.symbols
  |> List.filter_map @@ fun (s : Scip_proto.symbol_information) ->
     match (signature s, documentation s) with
     | None, None -> None
     | signature, documentation ->
         Some { symbol = symbol s.symbol; docs = { signature; documentation } }

let error (document : Scip_proto.document) =
  document.occurrences
  |> List.concat_map (fun (o : Scip_proto.occurrence) -> o.diagnostics)
  |> List.find_map @@ fun (d : Scip_proto.diagnostic) ->
     match d.severity with
     | Error -> Some d.message
     | Warning | Information | Hint | Unspecified_severity -> None

let read ~root ~tracked ~load bytes =
  let documents () =
    let index = decode bytes in
    let directory = directory ~root index in
    index.documents
    |> List.filter_map @@ fun (d : Scip_proto.document) : document option ->
       let path = Path.(directory / d.relative_path) in
       if tracked path then
         Some
           {
             path;
             occurrences = occurrences ~load path d;
             relationships = relationships d;
             descriptions = descriptions d;
             error = error d;
           }
       else None
  in
  match documents () with
  | documents -> Ok documents
  | exception Invalid problem -> Error problem
