open Database
open Model
open Types
open Columns

type row = {
  n : Batch_no.t;
  author : author;
  verdict : Verdict.t;
  body : string option;
  patchset : Patchset_no.t;
  submitted_at : Time.t;
}

let columns make author =
  Ty.(
    product make
    @@ proj batch_no (fun r -> r.n)
    @@ author
    @@ proj verdict (fun r -> r.verdict)
    @@ proj (option string) (fun r -> r.body)
    @@ proj patchset_no (fun r -> r.patchset)
    @@ proj time (fun r -> r.submitted_at)
    @@ proj_end)

let row =
  columns
    (fun n author verdict body patchset submitted_at ->
      Ok { n; author; verdict; body; patchset; submitted_at })
    (Ty.proj author (fun r -> r.author))

(* What is written: the author's name, without the kind [authors] holds. *)
let stored =
  columns
    (fun _ _ _ _ _ _ -> Error "Batches.stored is only written")
    (Ty.proj author_name (fun r -> r.author.name))

let next_no_sql = next_no_of "batches"
let next_no db rid = Batch_no.of_int (Db.find db next_no_sql rid)

let insert_sql =
  Db.Sql.v
    Ty.(t2 review_id stored -->. unit)
    {|
      INSERT INTO batches (
        review,
        n,
        author,
        verdict,
        body,
        patchset,
        submitted_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?)
    |}

let insert db rid b = Db.exec db insert_sql (rid, b)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    (Format.asprintf
       {|
         SELECT n, author, authors.kind, verdict, body, patchset, submitted_at
         FROM batches
         %s
         WHERE review = ?
         ORDER BY submitted_at, n
       |}
       (with_kind ~table:"batches" ~column:"author"))

let all db rid = Db.collect db all_sql rid
