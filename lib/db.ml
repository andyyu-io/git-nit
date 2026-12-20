type t = Sqlite3.db
type value = Sqlite3.Data.t
type row = Sqlite3.stmt

module Sql = struct
  type t = string

  (* Statements are made when their modules initialise, so this only grows at
     startup. *)
  let made = ref []

  let v s =
    made := s :: !made;
    s

  let text s = s
  let all () = List.rev !made
end

let failed db sql rc =
  Format.kasprintf failwith "sqlite: %s: %s (%s)" (Sqlite3.Rc.to_string rc)
    (Sqlite3.errmsg db) sql

let with_stmt db sql params f =
  let stmt = Sqlite3.prepare db sql in
  Fun.protect
    ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
    (fun () ->
      (match Sqlite3.bind_values stmt params with
      | Sqlite3.Rc.OK -> ()
      | rc -> failed db sql rc);
      f stmt)

let rows db sql params row =
  with_stmt db sql params (fun stmt ->
      let rec go acc =
        match Sqlite3.step stmt with
        | Sqlite3.Rc.ROW -> go (row stmt :: acc)
        | Sqlite3.Rc.DONE -> List.rev acc
        | rc -> failed db sql rc
      in
      go [])

let one db sql params row =
  match rows db sql params row with
  | [ x ] -> x
  | found ->
      Format.kasprintf failwith "expected one row, got %d (%s)"
        (List.length found) sql

let run db sql = ignore (rows db sql [] (fun _ -> ()))
let query = rows
let query_one = one
let exec db sql params = ignore (rows db sql params (fun _ -> ()))

let open_ path =
  let db = Sqlite3.db_open path in
  Sqlite3.busy_timeout db 5000;
  run db "PRAGMA journal_mode=WAL";
  run db "PRAGMA foreign_keys=ON";
  run db "PRAGMA synchronous=NORMAL";
  db

let close db = ignore (Sqlite3.db_close db)

let in_transaction db begin_ f =
  run db begin_;
  match f () with
  | v ->
      run db "COMMIT";
      v
  | exception e ->
      let bt = Printexc.get_raw_backtrace () in
      (try run db "ROLLBACK" with Failure _ -> ());
      Printexc.raise_with_backtrace e bt

let deferred db f = in_transaction db "BEGIN" f
let immediate db f = in_transaction db "BEGIN IMMEDIATE" f

let exec_script db script =
  match Sqlite3.exec db script with
  | Sqlite3.Rc.OK -> ()
  | rc -> failed db script rc

let query_plan db sql =
  rows db (Format.asprintf "EXPLAIN QUERY PLAN %s" sql) [] (fun r ->
      Sqlite3.column_text r 3)

let data_version db =
  one db "PRAGMA data_version" [] (fun r -> Sqlite3.column_int r 0)

let last_insert_rowid db = Int64.to_int (Sqlite3.last_insert_rowid db)
let changes db = Sqlite3.changes db

module Param = struct
  let text s = Sqlite3.Data.TEXT s
  let int n = Sqlite3.Data.INT (Int64.of_int n)
  let opt f = function Some x -> f x | None -> Sqlite3.Data.NULL
  let null = Sqlite3.Data.NULL
end

module Col = struct
  let text = Sqlite3.column_text
  let int = Sqlite3.column_int

  let text_opt row i =
    match Sqlite3.column row i with
    | Sqlite3.Data.NULL -> None
    | _ -> Some (Sqlite3.column_text row i)

  let int_opt row i =
    match Sqlite3.column row i with
    | Sqlite3.Data.NULL -> None
    | _ -> Some (Sqlite3.column_int row i)
end
