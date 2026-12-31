open Indexer
module Browse_raw = Merlin_specific.Browse_raw
module Cmt_format = Ocaml_typing.Cmt_format
module Env = Ocaml_typing.Env
module Location = Ocaml_parsing.Location
module Longident = Ocaml_parsing.Longident
module Magic_numbers = Ocaml_typing.Magic_numbers
module Printtyp = Ocaml_typing.Printtyp
module Shape_reduce = Ocaml_typing.Shape_reduce
module Type_utils = Merlin_analysis.Type_utils
module Typedtree = Ocaml_typing.Typedtree
module Uid = Ocaml_typing.Shape.Uid

type span = { site : Code_index.site; length : int }

type name = {
  uid : Uid.t;
  text : string;
  at : span;
  signature : string option;
  comment : string option;
}

type use = { text : string; at : span; target : Shape_reduce.result }
type link = { definition : Uid.t; declaration : Uid.t }

type t = {
  name : string;
  source : Path.t option;
  names : name list;
  uses : use list;
  links : link list;
  shape : Ocaml_typing.Shape.t option;
  env : Env.t;
}

let span ({ loc_start; loc_end; loc_ghost } : Location.t) =
  if loc_ghost || loc_start.pos_lnum <> loc_end.pos_lnum then None
  else
    let path = Path.of_string loc_start.pos_fname in
    let line = loc_start.pos_lnum - 1 in
    let byte = loc_start.pos_cnum - loc_start.pos_bol in
    let length = loc_end.pos_cnum - loc_start.pos_cnum in
    Some { site = { path; position = { line; byte } }; length }

let printed print value = Some (Format.asprintf "%a" print value)
let typ = printed Printtyp.type_scheme

let named node uid ?signature ({ txt = text; loc } : string Location.loc) =
  span loc
  |> Option.map @@ fun at ->
     let comment =
       Browse_raw.node_attributes node
       |> Type_utils.read_doc_attributes
       |> Option.map @@ fun (comment, _) -> String.trim comment
     in
     { uid; text; at; signature; comment }

let maybe_named node uid ({ txt; loc } : string option Location.loc) =
  Option.bind txt @@ fun txt -> named node uid { txt; loc }

(* What one node of the typed tree names. *)
let names_of (node : Browse_raw.node) =
  match node with
  | Value_binding binding ->
      Typedtree.let_bound_idents_full [ binding ]
      |> List.filter_map @@ fun (_, name, t, uid) ->
         named node uid ?signature:(typ t) name
  | Pattern { pat_desc = Tpat_var (_, name, uid); pat_type; _ } ->
      Option.to_list (named node uid ?signature:(typ pat_type) name)
  | Pattern { pat_desc = Tpat_alias (_, _, name, uid, t); _ } ->
      Option.to_list (named node uid ?signature:(typ t) name)
  | Value_description { val_name; val_val; _ } ->
      Option.to_list
        (named node val_val.val_uid ?signature:(typ val_val.val_type) val_name)
  | Type_declaration { typ_id; typ_name; typ_type; _ } ->
      let signature = printed (Printtyp.type_declaration typ_id) typ_type in
      Option.to_list (named node typ_type.type_uid ?signature typ_name)
  | Label_declaration { ld_name; ld_uid; ld_type; _ } ->
      Option.to_list
        (named node ld_uid ?signature:(typ ld_type.ctyp_type) ld_name)
  | Constructor_declaration { cd_name; cd_uid; _ } ->
      Option.to_list (named node cd_uid cd_name)
  | Extension_constructor { ext_id; ext_name; ext_type; _ } ->
      let signature =
        printed (Printtyp.extension_constructor ext_id) ext_type
      in
      Option.to_list (named node ext_type.ext_uid ?signature ext_name)
  | Module_binding { mb_name; mb_uid; _ } ->
      Option.to_list (maybe_named node mb_uid mb_name)
  | Module_declaration { md_name; md_uid; _ } ->
      Option.to_list (maybe_named node md_uid md_name)
  | Module_type_declaration { mtd_name; mtd_uid; _ } ->
      Option.to_list (named node mtd_uid mtd_name)
  | Class_declaration { ci_id_name; ci_decl; _ } ->
      Option.to_list (named node ci_decl.cty_uid ci_id_name)
  | Class_description { ci_id_name; ci_decl; _ } ->
      Option.to_list (named node ci_decl.cty_uid ci_id_name)
  | Class_type_declaration { ci_id_name; ci_decl; _ } ->
      Option.to_list (named node ci_decl.cty_uid ci_id_name)
  | _ -> []

let names (cmt : Cmt_format.cmt_infos) =
  let rec visit env node found =
    Browse_raw.fold_node visit env node (List.rev_append (names_of node) found)
  in
  let of_root root = List.rev (visit cmt.cmt_initial_env root []) in
  match cmt.cmt_annots with
  | Implementation structure -> of_root (Structure structure)
  | Interface signature -> of_root (Signature signature)
  | Packed _ | Partial_implementation _ | Partial_interface _ -> []

(* The location of [A.b] is of all of it, but only [b] is what it names. *)
let last ({ txt; loc } : Longident.t Location.loc) : string Location.loc option
    =
  match txt with
  | Lident txt -> Some { txt; loc }
  | Ldot (_, name) -> Some name
  | Lapply _ -> None

let use (lid, target) =
  Option.bind (last lid) @@ fun { txt = text; loc } ->
  span loc |> Option.map @@ fun at -> { text; at; target }

let link (kind, definition, declaration) =
  match (kind : Cmt_format.dependency_kind) with
  | Definition_to_declaration -> Some { definition; declaration }
  | Declaration_to_declaration -> None

let read path =
  match Cmt_format.read_cmt (Path.to_string path) with
  | exception (Magic_numbers.Cmi.Error _ | Cmt_format.Error _ | End_of_file) ->
      None
  | cmt ->
      Some
        {
          name = cmt.cmt_modname;
          source = Option.map Path.of_string cmt.cmt_sourcefile;
          names = names cmt;
          uses = List.filter_map use cmt.cmt_ident_occurrences;
          links = List.filter_map link cmt.cmt_declaration_dependencies;
          shape = cmt.cmt_impl_shape;
          env = cmt.cmt_initial_env;
        }
