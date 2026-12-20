type value = Sqlite3.Data.t
type row = Sqlite3.stmt

module Sql = struct
  type t = { id : int; text : string }

  (* Statements are made when their modules initialise, so this only grows at
     startup. *)
  let made = ref []

  let v text =
    let s = { id = List.length !made; text } in
    made := s :: !made;
    s

  let text s = s.text
  let all () = List.rev !made
end

(* A statement prepared on a connection, kept for the connection's life. Busy
   while its rows are being read, so a query can't reuse it from inside its
   own row callback. *)
type prepared = { stmt : Sqlite3.stmt; mutable busy : bool }
type t = { db : Sqlite3.db; prepared : (int, prepared) Hashtbl.t }

let failed db sql rc =
  Format.kasprintf failwith "sqlite: %s: %s (%s)" (Sqlite3.Rc.to_string rc)
    (Sqlite3.errmsg db) sql

let step_all db text stmt params row =
  (match Sqlite3.bind_values stmt params with
  | Sqlite3.Rc.OK -> ()
  | rc -> failed db text rc);
  let rec go acc =
    match Sqlite3.step stmt with
    | Sqlite3.Rc.ROW -> go (row stmt :: acc)
    | Sqlite3.Rc.DONE -> List.rev acc
    | rc -> failed db text rc
  in
  go []

(* A statement used once, such as a pragma: prepared, run and finalized. *)
let once t text params row =
  let stmt = Sqlite3.prepare t.db text in
  Fun.protect
    ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
    (fun () -> step_all t.db text stmt params row)

let prepared t (sql : Sql.t) =
  match Hashtbl.find_opt t.prepared sql.id with
  | Some p -> p
  | None ->
      let p = { stmt = Sqlite3.prepare t.db sql.text; busy = false } in
      Hashtbl.add t.prepared sql.id p;
      p

let query t (sql : Sql.t) params row =
  let p = prepared t sql in
  if p.busy then
    Format.kasprintf failwith "statement used while its rows are read (%s)"
      sql.text;
  p.busy <- true;
  Fun.protect
    ~finally:(fun () ->
      ignore (Sqlite3.reset p.stmt);
      ignore (Sqlite3.clear_bindings p.stmt);
      p.busy <- false)
    (fun () -> step_all t.db sql.text p.stmt params row)

let one text = function
  | [ x ] -> x
  | found ->
      Format.kasprintf failwith "expected one row, got %d (%s)"
        (List.length found) text

let query_one t (sql : Sql.t) params row = one sql.text (query t sql params row)
let exec t sql params = ignore (query t sql params (fun _ -> ()))
let run t text = ignore (once t text [] (fun _ -> ()))

let open_ path =
  let t = { db = Sqlite3.db_open path; prepared = Hashtbl.create 64 } in
  Sqlite3.busy_timeout t.db 5000;
  run t "PRAGMA journal_mode=WAL";
  run t "PRAGMA foreign_keys=ON";
  run t "PRAGMA synchronous=NORMAL";
  t

let close t =
  Hashtbl.iter (fun _ p -> ignore (Sqlite3.finalize p.stmt)) t.prepared;
  Hashtbl.reset t.prepared;
  ignore (Sqlite3.db_close t.db)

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

let exec_script t script =
  match Sqlite3.exec t.db script with
  | Sqlite3.Rc.OK -> ()
  | rc -> failed t.db script rc

let query_plan t (sql : Sql.t) =
  once t (Format.asprintf "EXPLAIN QUERY PLAN %s" sql.text) [] (fun r ->
      Sqlite3.column_text r 3)

let data_version t =
  let text = "PRAGMA data_version" in
  one text (once t text [] (fun r -> Sqlite3.column_int r 0))

let last_insert_rowid t = Int64.to_int (Sqlite3.last_insert_rowid t.db)
let changes t = Sqlite3.changes t.db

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
