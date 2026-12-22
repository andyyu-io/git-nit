module Log = (val Logging.source "git-nit.storage" ~doc:"The database")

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
    made := { text } :: !made;
    { text; request = Caqti.Templater.static typ text }

  let text (s : any) = s.text
  let all () = List.rev !made
end

type t = { conn : Caqti_eio.connection }

let or_fail = Caqti_eio.or_fail
let sql_field = Logging.string "sql" ~doc:"A statement, without its values."

(* A statement's text on one line. *)
let one_line text =
  String.concat " " (List.map String.trim (String.split_on_char '\n' text))

(* Runs a statement and logs it. *)
let logged (sql : _ Sql.t) run =
  let elapsed = Logging.stopwatch () in
  let result = run sql.request in
  Log.debug (fun m ->
      m "ran a statement"
        ~tags:
          Logs.Tag.(
            empty
            |> add sql_field (one_line sql.text)
            |> add Logging.duration (elapsed ())));
  result

let exec_unlogged (t : t) req params =
  let module C = (val t.conn) in
  or_fail (C.exec req params)

let find_unlogged (t : t) req params =
  let module C = (val t.conn) in
  or_fail (C.find req params)

let collect_unlogged (t : t) req params =
  let module C = (val t.conn) in
  or_fail (C.collect_list req params)

let exec t sql params = logged sql (fun req -> exec_unlogged t req params)
let find t sql params = logged sql (fun req -> find_unlogged t req params)
let collect t sql params = logged sql (fun req -> collect_unlogged t req params)

let affected (t : t) sql params =
  let module C = (val t.conn) in
  logged sql @@ fun req ->
  match C.exec_with_affected_count req params with
  | Ok n -> n
  | Error `Unsupported -> failwith "the sqlite3 driver can't count changed rows"
  | Error (#Caqti.Error.t as e) -> raise (Caqti.Error.Exn e)

let find_opt (t : t) sql params =
  let module C = (val t.conn) in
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
let use_wal t clock =
  let deadline = Eio.Time.now clock +. busy_seconds in
  let rec go () =
    match find_unlogged t journal_mode () with
    | (_ : string) -> ()
    | exception Caqti.Error.Exn e
      when is_busy e && Eio.Time.now clock < deadline ->
        Eio.Time.sleep clock 0.01;
        go ()
  in
  go ()

let open_ ~sw ~(stdenv : Caqti_eio.stdenv) path =
  let uri =
    Uri.make ~scheme:"sqlite3" ~path ~query:[ ("busy_timeout", [ "5000" ]) ] ()
  in
  let conn = or_fail (Caqti_eio_unix.connect ~sw ~stdenv uri) in
  let t = { conn } in
  use_wal t stdenv#clock;
  exec_unlogged t foreign_keys ();
  exec_unlogged t synchronous ();
  t

let close (t : t) =
  let module C = (val t.conn) in
  C.disconnect ()

let in_transaction t begin_ f =
  exec_unlogged t begin_ ();
  match f () with
  | v ->
      exec_unlogged t commit ();
      v
  | exception e ->
      let bt = Printexc.get_raw_backtrace () in
      (try exec_unlogged t rollback () with Caqti.Error.Exn _ -> ());
      Printexc.raise_with_backtrace e bt

let deferred t f = in_transaction t begin_deferred f
let immediate t f = in_transaction t begin_immediate f

(* Run as written, without Caqti parsing it. With no parameters and no rows,
   the driver hands the text to sqlite3_exec, which runs every statement in
   it. *)
let script_sql text =
  Caqti.Templater.direct_gen
    Caqti.Templater.T.(unit -->. unit)
    (fun _ -> Caqti.Template.Query.lit text)

let exec_script t script = exec_unlogged t (script_sql script) ()

(* Unbound parameters are NULL to SQLite, which is enough for a plan. *)
let plan_sql (sql : Sql.any) =
  Caqti.Templater.direct_gen
    Caqti.Templater.T.(unit -->* t4 int int int string)
    (fun _ ->
      Caqti.Template.Query.lit
        (Format.asprintf "EXPLAIN QUERY PLAN %s" sql.text))

let query_plan t sql =
  List.map
    (fun (_, _, _, detail) -> detail)
    (collect_unlogged t (plan_sql sql) ())

let data_version t = find_unlogged t data_version_sql ()
