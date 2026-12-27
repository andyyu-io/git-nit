(* Where the names in a repository's files are defined and used. *)

type position = {
  line : int;  (** From 0. *)
  byte : int;  (** Within the line, from 0. *)
}

type site = { path : Path.t; position : position }

let compare_site a b =
  match Path.compare a.path b.path with
  | 0 -> (
      match Int.compare a.position.line b.position.line with
      | 0 -> Int.compare a.position.byte b.position.byte
      | order -> order)
  | order -> order

module Site_map = Map.Make (struct
  type t = site

  let compare = compare_site
end)

type definition = {
  at : site;
  name : string option;
      (** [None] where the source doesn't have the name, as at the start of a
          file that is a module. *)
  documentation : string option;
      (** What the server shows for it on hover, in Markdown, if anything. *)
}

type kind = Use | Declaration  (** In an interface, such as an [.mli]. *)

type reference = {
  at : site;
  length : int;  (** In bytes. *)
  kind : kind;
  definition : site;
}

type error = { at : site; message : string }
(** What the language server says is wrong with a file, such as a module it
    can't find: names there may be missing from the index. *)

type file = {
  path : Path.t;
  language : string;  (** What the language server protocol calls it. *)
}

type t = {
  files : file list;  (** Those indexed, in order of path. *)
  definitions : definition list;
      (** What the references refer to, in order of site. *)
  references : reference list;  (** In order of site. *)
  errors : error list;  (** In order of site. *)
}
