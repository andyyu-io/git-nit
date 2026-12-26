open Database
open Model
open Types
open Columns

type kind =
  | Patchset_published of Patchset_no.t
  | Batch_published of Batch_no.t
  | Review_closed
  | Mirror_synced

type row = { seq : Event_seq.t; review : Review_id.t; kind : kind }

let encode = function
  | Patchset_published n -> Ok ("patchset", Some n, None)
  | Batch_published n -> Ok ("batch", None, Some n)
  | Review_closed -> Ok ("closed", None, None)
  | Mirror_synced -> Ok ("synced", None, None)

let decode = function
  | "patchset", Some n, None -> Ok (Patchset_published n)
  | "batch", None, Some n -> Ok (Batch_published n)
  | "closed", None, None -> Ok Review_closed
  | "synced", None, None -> Ok Mirror_synced
  | name, _, _ -> Error (Format.asprintf "a malformed %s event" name)

let kind =
  Ty.(custom ~encode ~decode (t3 string (option patchset_no) (option batch_no)))

let insert_sql =
  Db.Sql.v
    Ty.(t4 review_id kind author_name time -->. unit)
    {|
      INSERT INTO events (
        review,
        kind,
        patchset,
        batch,
        author,
        occurred_at
      )
      VALUES (?, ?, ?, ?, ?, ?)
    |}

let insert db rid kind ~author ~occurred_at =
  Db.exec db insert_sql (rid, kind, author, occurred_at)

let row =
  Ty.(
    product (fun seq review kind -> Ok { seq; review; kind })
    @@ proj event_seq (fun r -> r.seq)
    @@ proj review_id (fun r -> r.review)
    @@ proj kind (fun r -> r.kind)
    @@ proj_end)

(* Ordered by sequence number rather than time: a cursor needs a value that
   only ever grows. *)
let after_sql =
  Db.Sql.v
    Ty.(t3 review_id event_seq author_name -->* row)
    {|
      SELECT seq, review, kind, patchset, batch
      FROM events
      WHERE review = ?
        AND seq > ?
        AND author <> ?
      ORDER BY seq
    |}

let after db rid ~viewer from = Db.collect db after_sql (rid, from, viewer)

let since_sql =
  Db.Sql.v
    Ty.(t2 event_seq int -->* row)
    {|
      SELECT seq, review, kind, patchset, batch
      FROM events
      WHERE seq > ?
      ORDER BY seq
      LIMIT ?
    |}

let since db from ~limit = Db.collect db since_sql (from, limit)

let latest_sql =
  Db.Sql.v
    Ty.(unit -->! event_seq)
    {|
      SELECT coalesce(max(seq), 0)
      FROM events
    |}

let latest db = Db.find db latest_sql ()
