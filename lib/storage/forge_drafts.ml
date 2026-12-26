open Database
open Model
open Types
open Columns

type row = { author : Author.t; forge_id : string; started_at : Time.t }

let row =
  Ty.(
    product (fun author forge_id started_at ->
        Ok { author; forge_id; started_at })
    @@ proj author_name (fun r -> r.author)
    @@ proj string (fun r -> r.forge_id)
    @@ proj time (fun r -> r.started_at)
    @@ proj_end)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    {|
      SELECT author, forge_id, started_at
      FROM forge_drafts
      WHERE review = ?
      ORDER BY author
    |}

let all db rid = Db.collect db all_sql rid

let set_sql =
  Db.Sql.v
    Ty.(t2 review_id row -->. unit)
    {|
      INSERT INTO forge_drafts (review, author, forge_id, started_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT (review, author) DO UPDATE SET
        forge_id = excluded.forge_id,
        started_at = excluded.started_at
    |}

let set db rid r = Db.exec db set_sql (rid, r)

let delete_sql =
  Db.Sql.v
    Ty.(t2 review_id author_name -->. unit)
    {|
      DELETE FROM forge_drafts
      WHERE review = ?
        AND author = ?
    |}

let delete db rid ~author = Db.exec db delete_sql (rid, author)
