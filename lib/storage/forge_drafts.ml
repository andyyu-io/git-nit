open Database
open Model
open Types
open Columns

type entry = { id : Draft_entry_id.t; text : string }

type row = {
  author : Author.t;
  forge_id : Forge_review_id.t option;
  verdict : Verdict.t;
  body : string option;
  published_at : Time.t option;
}

let row =
  Ty.(
    product (fun author forge_id verdict body published_at ->
        Ok { author; forge_id; verdict; body; published_at })
    @@ proj author_name (fun r -> r.author)
    @@ proj (option forge_review_id) (fun r -> r.forge_id)
    @@ proj verdict (fun r -> r.verdict)
    @@ proj (option string) (fun r -> r.body)
    @@ proj (option time) (fun r -> r.published_at)
    @@ proj_end)

let entry =
  Ty.(
    product (fun id text -> Ok { id; text })
    @@ proj draft_entry_id (fun e -> e.id)
    @@ proj string (fun e -> e.text)
    @@ proj_end)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    {|
      SELECT author, forge_id, verdict, body, published_at
      FROM forge_drafts
      WHERE review = ?
      ORDER BY author
    |}

let all db rid = Db.collect db all_sql rid

let entries_sql =
  Db.Sql.v
    Ty.(t2 review_id author_name -->* entry)
    {|
      SELECT entry, text
      FROM forge_draft_entries
      WHERE review = ?
        AND author = ?
      ORDER BY entry
    |}

let entries db rid ~author = Db.collect db entries_sql (rid, author)

let delete_entries_sql =
  Db.Sql.v
    Ty.(t2 review_id author_name -->. unit)
    {|
      DELETE FROM forge_draft_entries
      WHERE review = ?
        AND author = ?
    |}

let delete_sql =
  Db.Sql.v
    Ty.(t2 review_id author_name -->. unit)
    {|
      DELETE FROM forge_drafts
      WHERE review = ?
        AND author = ?
    |}

let delete db rid ~author =
  Db.exec db delete_entries_sql (rid, author);
  Db.exec db delete_sql (rid, author)

let insert_sql =
  Db.Sql.v
    Ty.(t4 review_id author_name verdict (option string) -->. unit)
    {|
      INSERT INTO forge_drafts (review, author, verdict, body)
      VALUES (?, ?, ?, ?)
    |}

let insert_entry_sql =
  Db.Sql.v
    Ty.(t3 review_id author_name entry -->. unit)
    {|
      INSERT INTO forge_draft_entries (review, author, entry, text)
      VALUES (?, ?, ?, ?)
    |}

let start db rid ~author verdict ~body entries =
  delete db rid ~author;
  Db.exec db insert_sql (rid, author, verdict, body);
  entries |> List.iter (fun e -> Db.exec db insert_entry_sql (rid, author, e))

let set_forge_id_sql =
  Db.Sql.v
    Ty.(t3 forge_review_id review_id author_name -->. unit)
    {|
      UPDATE forge_drafts
      SET forge_id = ?
      WHERE review = ?
        AND author = ?
    |}

let set_forge_id db rid ~author id =
  Db.exec db set_forge_id_sql (id, rid, author)

let set_published_sql =
  Db.Sql.v
    Ty.(t3 time review_id author_name -->. unit)
    {|
      UPDATE forge_drafts
      SET published_at = ?
      WHERE review = ?
        AND author = ?
    |}

let set_published db rid ~author at =
  Db.exec db set_published_sql (at, rid, author)
