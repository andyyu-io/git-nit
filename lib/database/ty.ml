(* How the domain types are stored: what {!Db.Sql.v} statements take and
   return. Includes Caqti's own types and arrows, so a statement's type reads
   [Ty.(t2 review_id thread_no -->* comment)]. *)

include Caqti.Templater.T
open Model.Ids

let custom = Caqti.Template.Row_type.custom
let product = Caqti.Template.Row_type.product
let proj = Caqti.Template.Row_type.proj
let proj_end = Caqti.Template.Row_type.proj_end

let id of_int to_int =
  custom ~encode:(fun x -> Ok (to_int x)) ~decode:(fun n -> Ok (of_int n)) int

let text_as of_string to_string =
  custom
    ~encode:(fun x -> Ok (to_string x))
    ~decode:(fun s -> Ok (of_string s))
    string

(* A value stored as one of a fixed set of names. *)
let named what of_string to_string =
  custom
    ~encode:(fun x -> Ok (to_string x))
    ~decode:(fun s ->
      match of_string s with
      | Some x -> Ok x
      | None -> Error (Format.asprintf "unknown %s: %s" what s))
    string

let review_id = id Review_id.of_int Review_id.to_int
let thread_no = id Thread_no.of_int Thread_no.to_int
let patchset_no = id Patchset_no.of_int Patchset_no.to_int
let batch_no = id Batch_no.of_int Batch_no.to_int
let comment_id = id Comment_id.of_int Comment_id.to_int
let draft_entry_id = id Draft_entry_id.of_int Draft_entry_id.to_int
let symbol_id = id Symbol_id.of_int Symbol_id.to_int
let event_seq = id Event_seq.of_int Event_seq.to_int
let author_name = text_as Author.of_string Author.to_string
let oid = text_as Oid.of_string Oid.to_string
let blob_id = text_as Blob_id.of_string Blob_id.to_string

let time =
  custom
    ~encode:(fun t -> Ok (Time.to_string t))
    ~decode:(fun s ->
      match Time.of_string s with
      | t -> Ok t
      | exception Invalid_argument msg -> Error msg)
    string
