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

let ordinal what of_one_based to_one_based =
  custom
    ~encode:(fun x -> Ok (to_one_based x))
    ~decode:(fun n ->
      Option.to_result (of_one_based n)
        ~none:(Format.asprintf "%s %d, but they count from 1" what n))
    int

let line = ordinal "line" Line.of_one_based Line.to_one_based
let col = ordinal "column" Col.of_one_based Col.to_one_based
let oid = text_as Oid.of_string Oid.to_string
let blob_id = text_as Blob_id.of_string Blob_id.to_string
let path = text_as Path.of_string Path.to_string

let time =
  custom
    ~encode:(fun t -> Ok (Time.to_string t))
    ~decode:(fun s ->
      match Time.of_string s with
      | t -> Ok t
      | exception Invalid_argument msg -> Error msg)
    string
