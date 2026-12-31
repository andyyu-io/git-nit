open Database
open Model
open Types
open Columns

type row = {
  n : Thread_no.t;
  snapshot : Snapshot_no.t;
  path : Path.t;
  side : Side.t;
  first : Line.t;
  last : Line.t;
  quoted : string;
  created_by : author;
  created_at : Time.t;
}

let columns make created_by =
  Ty.(
    product make
    @@ proj thread_no (fun r -> r.n)
    @@ proj snapshot_no (fun r -> r.snapshot)
    @@ proj path (fun r -> r.path)
    @@ proj side (fun r -> r.side)
    @@ proj line (fun r -> r.first)
    @@ proj line (fun r -> r.last)
    @@ proj string (fun r -> r.quoted)
    @@ created_by
    @@ proj time (fun r -> r.created_at)
    @@ proj_end)

let row =
  columns
    (fun n snapshot path side first last quoted created_by created_at ->
      Ok
        { n; snapshot; path; side; first; last; quoted; created_by; created_at })
    (Ty.proj author (fun r -> r.created_by))

(* What is written: the author's name, without the kind [authors] holds. *)
let stored =
  columns
    (fun _ _ _ _ _ _ _ _ _ -> Error "Threads.stored is only written")
    (Ty.proj author_name (fun r -> r.created_by.name))

let next_no_sql = next_no_of "threads"
let next_no db rid = Thread_no.of_int (Db.find db next_no_sql rid)

let insert_sql =
  Db.Sql.v
    Ty.(t2 review_id stored -->. unit)
    {|
      INSERT INTO threads (
        review,
        n,
        snapshot,
        path,
        side,
        first_line,
        last_line,
        quoted,
        created_by,
        created_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    |}

let insert db rid t = Db.exec db insert_sql (rid, t)

let all_sql =
  Db.Sql.v
    Ty.(review_id -->* row)
    (Format.asprintf
       {|
         SELECT
           n,
           snapshot,
           path,
           side,
           first_line,
           last_line,
           quoted,
           created_by,
           authors.kind,
           created_at
         FROM threads
         %s
         WHERE review = ?
         ORDER BY created_at, n
       |}
       (with_kind ~table:"threads" ~column:"created_by"))

let all db rid = Db.collect db all_sql rid

let exists_sql =
  Db.Sql.v
    Ty.(t2 review_id thread_no -->? int)
    {|
      SELECT 1
      FROM threads
      WHERE review = ?
        AND n = ?
    |}

let exists db rid tn = Option.is_some (Db.find_opt db exists_sql (rid, tn))
