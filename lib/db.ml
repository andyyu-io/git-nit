(* Caqti does the typed parameters and rows and keeps each connection's
   prepared statements. The raw SQLite handle is used only for what Caqti has
   no request for: running a script of several statements, and asking SQLite
   how it would run a statement. *)

module Sql = struct
  type ('a, 'b, 'm) t = ('a, 'b, 'm) Caqti.Template.Request.t
  type any = { text : string }

  (* Statements are made when their modules initialise, so this only grows at
     startup. *)
  let made = ref []

  let v typ text =
    made := { text } :: !made;
    Caqti.Templater.static typ text

  let text s = s.text
  let all () = List.rev !made
end

type t = { conn : Caqti_eio.connection; raw : Sqlite3.db }

let or_fail = Caqti_eio.or_fail

let exec (t : t) req params =
  let module C = (val t.conn) in
  or_fail (C.exec req params)

let affected (t : t) req params =
  let module C = (val t.conn) in
  match C.exec_with_affected_count req params with
  | Ok n -> n
  | Error `Unsupported -> failwith "the sqlite3 driver can't count changed rows"
  | Error (#Caqti.Error.t as e) -> raise (Caqti.Error.Exn e)

let find (t : t) req params =
  let module C = (val t.conn) in
  or_fail (C.find req params)

let find_opt (t : t) req params =
  let module C = (val t.conn) in
  or_fail (C.find_opt req params)

let collect (t : t) req params =
  let module C = (val t.conn) in
  or_fail (C.collect_list req params)

(* Statements of the connection itself, which the query plan test skips. *)
let own typ text = Caqti.Templater.static typ text
let begin_deferred = own Caqti.Templater.T.(unit -->. unit) "BEGIN"
let begin_immediate = own Caqti.Templater.T.(unit -->. unit) "BEGIN IMMEDIATE"
let commit = own Caqti.Templater.T.(unit -->. unit) "COMMIT"
let rollback = own Caqti.Templater.T.(unit -->. unit) "ROLLBACK"

let journal_mode =
  own Caqti.Templater.T.(unit -->! string) "PRAGMA journal_mode=WAL"

let foreign_keys =
  own Caqti.Templater.T.(unit -->. unit) "PRAGMA foreign_keys=ON"

let synchronous =
  own Caqti.Templater.T.(unit -->. unit) "PRAGMA synchronous=NORMAL"

let data_version_sql =
  own Caqti.Templater.T.(unit -->! int) "PRAGMA data_version"

let open_ ~sw ~stdenv path =
  let uri =
    Uri.make ~scheme:"sqlite3" ~path ~query:[ ("busy_timeout", [ "5000" ]) ] ()
  in
  let conn = or_fail (Caqti_eio_unix.connect ~sw ~stdenv uri) in
  let module C = (val conn) in
  let raw =
    match C.driver_connection with
    | Some (Caqti_driver_sqlite3.Driver_connection db) -> db
    | Some _ | None -> failwith "the sqlite3 driver gave no SQLite handle"
  in
  let t = { conn; raw } in
  ignore (find t journal_mode ());
  exec t foreign_keys ();
  exec t synchronous ();
  t

let close (t : t) =
  let module C = (val t.conn) in
  C.disconnect ()

let in_transaction t begin_ f =
  exec t begin_ ();
  match f () with
  | v ->
      exec t commit ();
      v
  | exception e ->
      let bt = Printexc.get_raw_backtrace () in
      (try exec t rollback () with Caqti.Error.Exn _ -> ());
      Printexc.raise_with_backtrace e bt

let deferred t f = in_transaction t begin_deferred f
let immediate t f = in_transaction t begin_immediate f
let raw t f = Eio_unix.run_in_systhread (fun () -> f t.raw)

let failed db text rc =
  Format.kasprintf failwith "sqlite: %s: %s (%s)" (Sqlite3.Rc.to_string rc)
    (Sqlite3.errmsg db) text

let exec_script t script =
  raw t (fun db ->
      match Sqlite3.exec db script with
      | Sqlite3.Rc.OK -> ()
      | rc -> failed db script rc)

let query_plan t (sql : Sql.any) =
  raw t (fun db ->
      let text = Format.asprintf "EXPLAIN QUERY PLAN %s" sql.text in
      let stmt = Sqlite3.prepare db text in
      Fun.protect
        ~finally:(fun () -> ignore (Sqlite3.finalize stmt))
        (fun () ->
          let rec go acc =
            match Sqlite3.step stmt with
            | Sqlite3.Rc.ROW -> go (Sqlite3.column_text stmt 3 :: acc)
            | Sqlite3.Rc.DONE -> List.rev acc
            | rc -> failed db text rc
          in
          go []))

let data_version t = find t data_version_sql ()
