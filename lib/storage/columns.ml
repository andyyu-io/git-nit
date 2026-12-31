open Database
open Model
open Types

let review_id = Ty.id Review_id.of_int Review_id.to_int
let thread_no = Ty.id Thread_no.of_int Thread_no.to_int
let patchset_no = Ty.id Patchset_no.of_int Patchset_no.to_int
let batch_no = Ty.id Batch_no.of_int Batch_no.to_int
let review_comment_no = Ty.id Review_comment_no.of_int Review_comment_no.to_int
let comment_id = Ty.id Comment_id.of_int Comment_id.to_int
let draft_entry_id = Ty.id Draft_entry_id.of_int Draft_entry_id.to_int
let event_seq = Ty.id Event_seq.of_int Event_seq.to_int

let forge_thread_id =
  Ty.text_as Forge_thread_id.of_string Forge_thread_id.to_string

let forge_review_id =
  Ty.text_as Forge_review_id.of_string Forge_review_id.to_string

let author_name = Ty.text_as Author.of_string Author.to_string

(* The domain's enums, stored by name. *)

let side = Ty.named "side" Side.of_string Side.to_string
let verdict = Ty.named "verdict" Verdict.of_string Verdict.to_string

let review_state_kind =
  Ty.named "review state" Review_state_kind.of_string
    Review_state_kind.to_string

let thread_state =
  Ty.named "thread state" Thread_state.of_string Thread_state.to_string

let author_kind =
  Ty.named "author kind" Author_kind.of_string Author_kind.to_string

let pull_request_state =
  Ty.named "pull request state" Pull_request_state.of_string
    Pull_request_state.to_string

let forge_kind = Ty.named "forge" Forge_kind.of_string Forge_kind.to_string

(* An author as read: their name, and their kind from [authors], which a
   query joins on the name. Every name that acts has a row there, so a
   missing kind is a broken invariant. *)
let author =
  Ty.custom
    ~encode:(fun (a : author) -> Ok (a.name, Some a.kind))
    ~decode:(function
      | name, Some kind -> Ok ({ name; kind } : author)
      | name, None ->
          Error
            (Format.asprintf "author %a has no row in authors" Author.pp name))
    Ty.(t2 author_name (option author_kind))

(* The join that gives [author] its kind, for a table's column. *)
let with_kind ~table ~column =
  Format.asprintf "LEFT JOIN authors ON authors.name = %s.%s" table column

let next_no_of table =
  Db.Sql.v
    Ty.(review_id -->! int)
    (Format.asprintf
       {|
         SELECT coalesce(max(n), 0) + 1
         FROM %s
         WHERE review = ?
       |}
       table)
