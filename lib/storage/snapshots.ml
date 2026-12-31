open Database
open Model
open Types
open Columns

let snapshot =
  Ty.(
    product (fun n base_branch base head seen_at ->
        Ok ({ n; base_branch; base; head; seen_at } : snapshot))
    @@ proj snapshot_no (fun (r : snapshot) -> r.n)
    @@ proj string (fun (r : snapshot) -> r.base_branch)
    @@ proj oid (fun (r : snapshot) -> r.base)
    @@ proj oid (fun (r : snapshot) -> r.head)
    @@ proj time (fun (r : snapshot) -> r.seen_at)
    @@ proj_end)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* snapshot)
    {|
      SELECT n, base_branch, base, head, seen_at
      FROM snapshots
      WHERE review = ?
      ORDER BY seen_at, n
    |}

let all db rid = Db.collect db all_sql rid

let insert_sql =
  Db.Sql.v
    Ty.(t2 review_id snapshot -->. unit)
    {|
      INSERT INTO snapshots (review, n, base_branch, base, head, seen_at)
      VALUES (?, ?, ?, ?, ?, ?)
    |}

let insert db rid snapshot = Db.exec db insert_sql (rid, snapshot)
