open Database
open Model
open Types
open Columns

let kind_sql =
  Db.Sql.v
    Ty.(author_name -->? author_kind)
    {|
      SELECT kind
      FROM authors
      WHERE name = ?
    |}

let kind db name = Db.find_opt db kind_sql name

let insert_sql =
  Db.Sql.v
    Ty.(t2 author_name author_kind -->. unit)
    {|
      INSERT INTO authors (name, kind)
      VALUES (?, ?)
    |}

let insert db (a : author) = Db.exec db insert_sql (a.name, a.kind)

let all_sql =
  Db.Sql.v
    Ty.(unit -->* author)
    {|
      SELECT name, kind
      FROM authors
      ORDER BY name
    |}

let all db = Db.collect db all_sql ()
