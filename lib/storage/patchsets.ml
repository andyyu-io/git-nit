open Database
open Model
open Types
open Columns

let patchset =
  Ty.(
    product (fun n base_branch base head seen_at ->
        Ok ({ n; base_branch; base; head; seen_at } : patchset))
    @@ proj patchset_no (fun (r : patchset) -> r.n)
    @@ proj string (fun (r : patchset) -> r.base_branch)
    @@ proj oid (fun (r : patchset) -> r.base)
    @@ proj oid (fun (r : patchset) -> r.head)
    @@ proj time (fun (r : patchset) -> r.seen_at)
    @@ proj_end)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* patchset)
    {|
      SELECT n, base_branch, base, head, seen_at
      FROM patchsets
      WHERE review = ?
      ORDER BY seen_at, n
    |}

let all db rid = Db.collect db all_sql rid

let insert_sql =
  Db.Sql.v
    Ty.(t2 review_id patchset -->. unit)
    {|
      INSERT INTO patchsets (review, n, base_branch, base, head, seen_at)
      VALUES (?, ?, ?, ?, ?, ?)
    |}

let insert db rid patchset = Db.exec db insert_sql (rid, patchset)
