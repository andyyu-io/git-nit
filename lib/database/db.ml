module Log = (val Logging.source "git-nit.database" ~doc:"The database")

module Sql = struct
  type ('a, 'b, 'm) t = {
    text : string;
    request : ('a, 'b, 'm) Caqti.Template.Request.t;
  }

  type any = { text : string }

  (* Statements are made when their modules initialise, so this only grows at
     startup. *)
  let made = ref []

  let v typ text =
    let text = String.trim text in
    made := { text } :: !made;
    { text; request = Caqti.Templater.static typ text }

  let text (s : any) = s.text
  let all () = List.rev !made
end

type tx = { conn : Caqti_eio.connection }
type t = { tx : tx; lock : Eio.Mutex.t }

let or_fail = Caqti_eio.or_fail
let sql_field = Logging.string "sql" ~doc:"A statement, without its values."

(* A statement's text on one line. *)
let one_line text =
  String.split_on_char '\n' text
  |> List.map String.trim
  |> List.filter (fun line -> not (String.equal line ""))
  |> String.concat " "

(* Runs a statement and logs it. *)
let logged (sql : _ Sql.t) run =
  let elapsed = Logging.stopwatch () in
  let result = run sql.request in
  Log.debug (fun m ->
      m "ran a statement"
        [ sql_field (one_line sql.text); Logging.duration (elapsed ()) ]);
  result

let exec_unlogged (tx : tx) req params =
  let module C = (val tx.conn) in
  or_fail (C.exec req params)

let find_unlogged (tx : tx) req params =
  let module C = (val tx.conn) in
  or_fail (C.find req params)

let collect_unlogged (tx : tx) req params =
  let module C = (val tx.conn) in
  or_fail (C.collect_list req params)

let exec tx sql params = logged sql (fun req -> exec_unlogged tx req params)
let find tx sql params = logged sql (fun req -> find_unlogged tx req params)

let collect tx sql params =
  logged sql (fun req -> collect_unlogged tx req params)

let affected (tx : tx) sql params =
  let module C = (val tx.conn) in
  logged sql @@ fun req ->
  match C.exec_with_affected_count req params with
  | Ok n -> n
  | Error `Unsupported -> failwith "the sqlite3 driver can't count changed rows"
  | Error (#Caqti.Error.t as e) -> raise (Caqti.Error.Exn e)

let find_opt (tx : tx) sql params =
  let module C = (val tx.conn) in
  logged sql (fun req -> or_fail (C.find_opt req params))

(* Statements of the connection itself, which the query plan test skips. They
   aren't logged: [watch] runs some of them 50 times a second. *)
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

let is_busy : Caqti.Error.t -> bool = function
  | `Request_failed
      { msg = Caqti_driver_sqlite3.Error_msg { errcode = BUSY; _ }; _ }
  | `Response_failed
      { msg = Caqti_driver_sqlite3.Error_msg { errcode = BUSY; _ }; _ } ->
      true
  | _ -> false

let busy_seconds = 5.0

(* Two connections putting a new file in WAL mode at once fail as busy without
   waiting for [busy_timeout]. *)
let use_wal tx clock =
  let deadline = Eio.Time.now clock +. busy_seconds in
  let rec go () =
    match find_unlogged tx journal_mode () with
    | (_ : string) -> ()
    | exception Caqti.Error.Exn e
      when is_busy e && Eio.Time.now clock < deadline ->
        Eio.Time.sleep clock 0.01;
        go ()
  in
  go ()

let open_ ~sw ~(stdenv : Caqti_eio.stdenv) path =
  let uri =
    Uri.make ~scheme:"sqlite3" ~path:(Path.to_string path)
      ~query:[ ("busy_timeout", [ "5000" ]) ]
      ()
  in
  let conn = or_fail (Caqti_eio_unix.connect ~sw ~stdenv uri) in
  let tx = { conn } in
  use_wal tx stdenv#clock;
  exec_unlogged tx foreign_keys ();
  exec_unlogged tx synchronous ();
  { tx; lock = Eio.Mutex.create () }

let locked t f = Eio.Mutex.use_ro t.lock (fun () -> f t.tx)

let close t =
  locked t @@ fun tx ->
  let module C = (val tx.conn) in
  C.disconnect ()

let in_transaction t begin_ f =
  locked t @@ fun tx ->
  exec_unlogged tx begin_ ();
  match f tx with
  | v ->
      exec_unlogged tx commit ();
      v
  | exception e ->
      let bt = Printexc.get_raw_backtrace () in
      (try exec_unlogged tx rollback () with Caqti.Error.Exn _ -> ());
      Printexc.raise_with_backtrace e bt

let read t f = in_transaction t begin_deferred f
let write t f = in_transaction t begin_immediate f

(* Run as written, without Caqti parsing it. With no parameters and no rows,
   the driver hands the text to sqlite3_exec, which runs every statement in
   it. *)
let script_sql text =
  Caqti.Templater.direct_gen
    Caqti.Templater.T.(unit -->. unit)
    (fun _ -> Caqti.Template.Query.lit text)

let exec_script tx script = exec_unlogged tx (script_sql script) ()

(* Unbound parameters are NULL to SQLite, which is enough for a plan. *)
let plan_sql (sql : Sql.any) =
  Caqti.Templater.direct_gen Caqti.Templater.T.(unit -->* t4 int int int string)
  @@ fun _ ->
  Caqti.Template.Query.lit (Format.asprintf "EXPLAIN QUERY PLAN %s" sql.text)

let query_plan tx sql =
  collect_unlogged tx (plan_sql sql) ()
  |> List.map (fun (_, _, _, detail) -> detail)

let data_version tx = find_unlogged tx data_version_sql ()

let sqlite_version_sql =
  own Caqti.Templater.T.(unit -->! string) "SELECT sqlite_version()"

let sqlite_version tx = find_unlogged tx sqlite_version_sql ()
let auto_vacuum_sql = own Caqti.Templater.T.(unit -->! int) "PRAGMA auto_vacuum"

(* What [PRAGMA auto_vacuum] says for a file that can be shrunk in place. *)
let incremental = 2

let shrink t =
  locked t @@ fun tx ->
  exec_script tx
    (if find_unlogged tx auto_vacuum_sql () = incremental then
       "PRAGMA incremental_vacuum"
     else
       {|
         PRAGMA auto_vacuum = INCREMENTAL;
         VACUUM;
       |})

let user_version_sql =
  own Caqti.Templater.T.(unit -->! int) "PRAGMA user_version"

let user_version tx = find_unlogged tx user_version_sql ()

let set_user_version tx version =
  exec_script tx (Format.asprintf "PRAGMA user_version = %d" version)
