open Database
open Model
open Types
open Columns

let get_sql =
  Db.Sql.v
    Ty.(t2 review_id author_name -->? event_seq)
    {|
      SELECT seq
      FROM cursors
      WHERE review = ?
        AND author = ?
    |}

let get db rid viewer =
  Db.find_opt db get_sql (rid, viewer)
  |> Option.value ~default:(Event_seq.of_int 0)

let advance_sql =
  Db.Sql.v
    Ty.(t3 review_id author_name event_seq -->. unit)
    {|
      INSERT INTO cursors (review, author, seq)
      VALUES (?, ?, ?)
      ON CONFLICT (review, author) DO UPDATE SET seq = max(seq, excluded.seq)
    |}

let advance db rid viewer s = Db.exec db advance_sql (rid, viewer, s)
