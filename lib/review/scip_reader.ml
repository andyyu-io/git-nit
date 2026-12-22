open Model
open Types
open Storage

exception Invalid of Error.scip_problem

let decode bytes =
  match Scip.decode_pb_index (Pbrt.Decoder.of_string bytes) with
  | index -> index
  | exception ((Pbrt.Decoder.Failure _ | Invalid_argument _) as e) ->
      raise (Invalid (Not_scip e))

(* The index's root as a prefix of paths from the repository's: [""], or a
   directory with its slash. *)
let prefix ~root (index : Scip.index) =
  let uri = match index.metadata with Some m -> m.project_root | None -> "" in
  let outside = Invalid (Outside_repository uri) in
  match Unix.realpath (Uri.pct_decode (Uri.path (Uri.of_string uri))) with
  | exception Unix.Unix_error _ -> raise outside
  | directory when String.equal directory root -> ""
  | directory ->
      let inside = Format.asprintf "%s/" root in
      if String.starts_with ~prefix:inside directory then
        let start = String.length inside in
        Format.asprintf "%s/"
          (String.sub directory start (String.length directory - start))
      else raise outside

type encoding = Utf8 | Utf16 | Utf32

let encoding (document : Scip.document) =
  match document.position_encoding with
  | Utf8_code_unit_offset_from_line_start -> Utf8
  | Utf16_code_unit_offset_from_line_start -> Utf16
  | Utf32_code_unit_offset_from_line_start -> Utf32
  | Unspecified_position_encoding ->
      raise (Invalid (No_position_encoding document.relative_path))

(* How much a decoded character counts for. A byte that isn't UTF-8 decodes to
   U+FFFD, but is still one byte. *)
let units encoding decoded =
  match encoding with
  | Utf8 -> Uchar.utf_decode_length decoded
  | Utf16 -> Uchar.utf_16_byte_length (Uchar.utf_decode_uchar decoded) / 2
  | Utf32 -> 1

(* An offset in a line of UTF-8 text, from counting in one encoding to UTF-16,
   if there is a character there or it is the line's end. *)
let to_utf16 encoding line offset =
  let rec from byte ~before ~utf16 =
    if before = offset then Some utf16
    else if before > offset || byte >= String.length line then None
    else
      let decoded = String.get_utf_8_uchar line byte in
      from
        (byte + Uchar.utf_decode_length decoded)
        ~before:(before + units encoding decoded)
        ~utf16:(utf16 + units Utf16 decoded)
  in
  from 0 ~before:0 ~utf16:0

let range (occurrence : Scip.occurrence) : Index_store.range option =
  let range line character end_line end_character : Index_store.range option =
    let position line character : Index_store.position =
      { line = Int32.to_int line; character = Int32.to_int character }
    in
    Some
      {
        start = position line character;
        end_ = position end_line end_character;
      }
  in
  match (occurrence.typed_range, occurrence.range) with
  | Some (Single_line_range r), _ ->
      range r.line r.start_character r.line r.end_character
  | Some (Multi_line_range r), _ ->
      range r.start_line r.start_character r.end_line r.end_character
  | None, [ line; start; end_ ] -> range line start line end_
  | None, [ line; start; end_line; end_ ] -> range line start end_line end_
  | None, _ -> None

let symbol name : Index_store.symbol =
  if String.starts_with ~prefix:"local " name then Local name else Global name

(* A position in a document counted in one encoding, in UTF-16. *)
let in_utf16 encoding ~document lines
    ({ line; character } : Index_store.position) : Index_store.position =
  let lines = Lazy.force lines in
  let found =
    if line < 0 || line >= Array.length lines then None
    else to_utf16 encoding lines.(line) character
  in
  match found with
  | Some character -> { line; character }
  | None -> raise (Invalid (Outside_document (document, line)))

let occurrences ~load path (document : Scip.document) =
  let position =
    match encoding document with
    | Utf16 -> Fun.id
    | (Utf8 | Utf32) as encoding ->
        let lines =
          lazy (Array.of_list (String.split_on_char '\n' (load path)))
        in
        in_utf16 encoding ~document:document.relative_path lines
  in
  let occurrence (o : Scip.occurrence) : Index_store.occurrence option =
    match (o.symbol, range o) with
    | "", _ -> None
    | _, None -> raise (Invalid (Malformed_range document.relative_path))
    | name, Some { start; end_ } ->
        Some
          {
            range = { start = position start; end_ = position end_ };
            symbol = symbol name;
            role = Symbol_role.of_scip o.symbol_roles;
          }
  in
  List.sort_uniq compare (List.filter_map occurrence document.occurrences)

let relations (r : Scip.relationship) : Symbol_relation.t list =
  List.filter_map
    (fun (relation, holds) -> if holds then Some relation else None)
    [
      (Symbol_relation.Implements, r.is_implementation);
      (Referenced_with, r.is_reference);
      (Defined_by, r.is_definition);
      (Has_type, r.is_type_definition);
    ]

let relationships (document : Scip.document) =
  let of_symbol (s : Scip.symbol_information) =
    List.concat_map
      (fun (r : Scip.relationship) ->
        List.map
          (fun relation : Index_store.relationship ->
            { symbol = symbol s.symbol; relation; other = symbol r.symbol })
          (relations r))
      s.relationships
  in
  List.sort_uniq compare (List.concat_map of_symbol document.symbols)

let read ~root ~tracked ~load ~name bytes =
  let documents () =
    let index = decode bytes in
    let prefix = prefix ~root index in
    List.filter_map
      (fun (d : Scip.document) : Index_store.document option ->
        let path = Format.asprintf "%s%s" prefix d.relative_path in
        if tracked path then
          Some
            {
              path;
              occurrences = occurrences ~load path d;
              relationships = relationships d;
            }
        else None)
      index.documents
  in
  try documents ()
  with Invalid problem -> Error.fail (Invalid_scip_file (name, problem))
