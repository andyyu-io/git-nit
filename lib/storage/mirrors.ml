open Database
open Columns

let find_sql =
  Db.Sql.v
    Ty.(t2 review_id string -->? string)
    {|
      SELECT contents
      FROM mirrors
      WHERE review = ?
        AND format = ?
    |}

let find db rid ~format = Db.find_opt db find_sql (rid, format)

let set_sql =
  Db.Sql.v
    Ty.(t4 review_id string string time -->. unit)
    {|
      INSERT INTO mirrors (review, format, contents, synced_at)
      VALUES (?, ?, ?, ?)
      ON CONFLICT (review) DO UPDATE SET
        format = excluded.format,
        contents = excluded.contents,
        synced_at = excluded.synced_at
    |}

let set db rid ~format contents ~synced_at =
  Db.exec db set_sql (rid, format, contents, synced_at)
