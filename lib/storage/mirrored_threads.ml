open Database
open Model
open Types
open Columns

type row = { n : Thread_no.t; forge_id : Forge_thread_id.t }

let row =
  Ty.(
    product (fun n forge_id -> Ok { n; forge_id })
    @@ proj thread_no (fun r -> r.n)
    @@ proj forge_thread_id (fun r -> r.forge_id)
    @@ proj_end)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    {|
      SELECT n, forge_id
      FROM mirrored_threads
      WHERE review = ?
      ORDER BY n
    |}

let all db rid = Db.collect db all_sql rid

let insert_sql =
  Db.Sql.v
    Ty.(t2 review_id row -->. unit)
    {|
      INSERT INTO mirrored_threads (review, n, forge_id)
      VALUES (?, ?, ?)
    |}

let number db rid forge_ids =
  let known = all db rid in
  let is_known id =
    List.exists (fun r -> Forge_thread_id.equal r.forge_id id) known
  in
  let last =
    List.last_opt known
    |> Option.fold ~none:0 ~some:(fun r -> Thread_no.to_int r.n)
  in
  forge_ids
  |> List.filter (fun id -> not (is_known id))
  |> List.iteri @@ fun i forge_id ->
     Db.exec db insert_sql
       (rid, { n = Thread_no.of_int (last + i + 1); forge_id })
