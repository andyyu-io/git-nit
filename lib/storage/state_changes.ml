open Database
open Model
open Types
open Columns

type row = {
  thread : Thread_no.t;
  author : author;
  state : Thread_state.t;
  patchset : Patchset_no.t;
  batch : Batch_no.t;
}

let row =
  Ty.(
    product (fun thread author state patchset batch ->
        Ok { thread; author; state; patchset; batch })
    @@ proj thread_no (fun r -> r.thread)
    @@ proj author (fun r -> r.author)
    @@ proj thread_state (fun r -> r.state)
    @@ proj patchset_no (fun r -> r.patchset)
    @@ proj batch_no (fun r -> r.batch)
    @@ proj_end)

let insert_sql =
  Db.Sql.v
    Ty.(
      t7 review_id thread_no author_name thread_state patchset_no batch_no time
      -->. unit)
    {|
      INSERT INTO state_changes (
        review,
        thread,
        author,
        state,
        patchset,
        batch,
        changed_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?)
    |}

let insert db rid tn ~author ~state ~patchset ~batch ~changed_at =
  Db.exec db insert_sql (rid, tn, author, state, patchset, batch, changed_at)

let select =
  Format.asprintf
    {|
      SELECT thread, author, authors.kind, state, patchset, batch
      FROM state_changes
      %s
    |}
    (with_kind ~table:"state_changes" ~column:"author")

let latest_sql =
  Db.Sql.v
    Ty.(t2 review_id thread_no -->? row)
    (Format.asprintf
       {|
         %s
         WHERE review = ?
           AND thread = ?
         ORDER BY changed_at DESC, id DESC
         LIMIT 1
       |}
       select)

let latest db rid tn = Db.find_opt db latest_sql (rid, tn)

let current db rid tn =
  match latest db rid tn with Some change -> change.state | None -> `Open

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    (Format.asprintf
       {|
         %s
         WHERE review = ?
         ORDER BY changed_at, id
       |}
       select)

let all db rid = Db.collect db all_sql rid

let in_thread tn rows =
  rows |> List.filter (fun r -> Thread_no.equal r.thread tn)

let in_batch bn rows = rows |> List.filter (fun r -> Batch_no.equal r.batch bn)
