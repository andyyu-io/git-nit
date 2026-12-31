open Database
open Model
open Types
open Columns

let columns make author =
  Ty.(
    product make
    @@ proj review_comment_no (fun (r : review_comment) -> r.n)
    @@ author
    @@ proj string (fun (r : review_comment) -> r.body)
    @@ proj (option batch_no) (fun (r : review_comment) -> r.batch)
    @@ proj time (fun (r : review_comment) -> r.created_at)
    @@ proj_end)

let row =
  columns
    (fun n author body batch created_at ->
      Ok ({ n; author; body; batch; created_at } : review_comment))
    (Ty.proj author (fun (r : review_comment) -> r.author))

(* What is written: the author's name, without the kind [authors] holds. *)
let stored =
  columns
    (fun _ _ _ _ _ -> Error "Review_comments.stored is only written")
    (Ty.proj author_name (fun (r : review_comment) -> r.author.name))

let next_no_sql = next_no_of "review_comments"
let next_no db rid = Review_comment_no.of_int (Db.find db next_no_sql rid)

let insert_sql =
  Db.Sql.v
    Ty.(t2 review_id stored -->. unit)
    {|
      INSERT INTO review_comments (review, n, author, body, batch, created_at)
      VALUES (?, ?, ?, ?, ?, ?)
    |}

let insert db rid comment = Db.exec db insert_sql (rid, comment)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    (Format.asprintf
       {|
         SELECT n, author, authors.kind, body, batch, created_at
         FROM review_comments
         %s
         WHERE review = ?
         ORDER BY created_at, n
       |}
       (with_kind ~table:"review_comments" ~column:"author"))

let all db rid = Db.collect db all_sql rid

let in_batch bn rows =
  rows
  |> List.find_opt @@ fun (r : review_comment) ->
     Option.equal Batch_no.equal r.batch (Some bn)
