open Database
open Model
open Types
open Columns

type row = {
  id : Comment_id.t;
  thread : Thread_no.t;
  author : author;
  body : string;
  suggestion : string option;
  batch : Batch_no.t;
  created_at : Time.t;
}

let row =
  Ty.(
    product (fun id thread author body suggestion batch created_at ->
        Ok { id; thread; author; body; suggestion; batch; created_at })
    @@ proj comment_id (fun r -> r.id)
    @@ proj thread_no (fun r -> r.thread)
    @@ proj author (fun r -> r.author)
    @@ proj string (fun r -> r.body)
    @@ proj (option string) (fun r -> r.suggestion)
    @@ proj batch_no (fun r -> r.batch)
    @@ proj time (fun r -> r.created_at)
    @@ proj_end)

let insert_sql =
  Db.Sql.v
    Ty.(
      t7 review_id thread_no author_name string (option string) batch_no time
      -->. unit)
    {|
      INSERT INTO comments (
        review,
        thread,
        author,
        body,
        suggestion,
        batch,
        created_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?)
    |}

let insert db rid tn ~author ~body ~suggestion ~batch ~created_at =
  Db.exec db insert_sql (rid, tn, author, body, suggestion, batch, created_at)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    (Format.asprintf
       {|
         SELECT
           id,
           thread,
           author,
           authors.kind,
           body,
           suggestion,
           batch,
           created_at
         FROM comments
         %s
         WHERE review = ?
         ORDER BY created_at, id
       |}
       (with_kind ~table:"comments" ~column:"author"))

let all db rid = Db.collect db all_sql rid

let in_thread tn rows =
  rows |> List.filter (fun r -> Thread_no.equal r.thread tn)

let in_batch bn rows = rows |> List.filter (fun r -> Batch_no.equal r.batch bn)
