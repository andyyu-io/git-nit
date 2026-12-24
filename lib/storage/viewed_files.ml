open Database
open Model
open Types
open Columns

type row = { path : Path.t; blobs : file_blobs; viewed_at : Time.t }

let old_blob = function
  | `Added _ -> None
  | `Deleted b -> Some b
  | `Changed ({ old_blob; _ } : changed_blobs) -> Some old_blob

let new_blob = function
  | `Added b -> Some b
  | `Deleted _ -> None
  | `Changed ({ new_blob; _ } : changed_blobs) -> Some new_blob

let blobs path old_blob new_blob =
  match (old_blob, new_blob) with
  | None, Some b -> Ok (`Added b)
  | Some b, None -> Ok (`Deleted b)
  | Some old_blob, Some new_blob -> Ok (`Changed { old_blob; new_blob })
  | None, None ->
      Error (Format.asprintf "viewed file %a has neither blob" Path.pp path)

let row =
  Ty.(
    product (fun path old_blob new_blob viewed_at ->
        Result.map
          (fun blobs -> { path; blobs; viewed_at })
          (blobs path old_blob new_blob))
    @@ proj path (fun r -> r.path)
    @@ proj (option blob_id) (fun r -> old_blob r.blobs)
    @@ proj (option blob_id) (fun r -> new_blob r.blobs)
    @@ proj time (fun r -> r.viewed_at)
    @@ proj_end)

let set_sql =
  Db.Sql.v
    Ty.(t3 review_id author_name row -->. unit)
    {|
      INSERT INTO viewed_files (
        review,
        viewer,
        path,
        old_blob,
        new_blob,
        viewed_at
      )
      VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT (review, viewer, path) DO UPDATE SET
        old_blob = excluded.old_blob,
        new_blob = excluded.new_blob,
        viewed_at = excluded.viewed_at
    |}

let set db rid ~viewer r = Db.exec db set_sql (rid, viewer, r)

let delete_sql =
  Db.Sql.v
    Ty.(t3 review_id author_name path -->. unit)
    {|
      DELETE FROM viewed_files
      WHERE review = ?
        AND viewer = ?
        AND path = ?
    |}

let delete db rid ~viewer path = Db.exec db delete_sql (rid, viewer, path)

let all_sql =
  Db.Sql.v
    Ty.(t2 review_id author_name -->* row)
    {|
      SELECT path, old_blob, new_blob, viewed_at
      FROM viewed_files
      WHERE review = ?
        AND viewer = ?
      ORDER BY viewed_at, path
    |}

let all db rid ~viewer = Db.collect db all_sql (rid, viewer)
