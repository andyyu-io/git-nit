open Model

module Log =
  (val Logging.source "git-nit.migrations" ~doc:"Changes to the schema")

let version_field = Logging.int "version" ~doc:"A version of the schema."
let steps_field = Logging.int "steps" ~doc:"How many migrations ran."

type migration = { version : int; name : string; up : string; down : string }
type direction = Up | Down

type entry = {
  seq : int;
  version : int;
  name : string;
  direction : direction;
  checksum : string;
  down : string option;
  applied_at : Ids.Time.t;
}

type step = {
  version : int;
  name : string;
  direction : direction;
  sql : string;
  checksum : string;
  down : string option;
}

type last = Frozen | Mutable

let checksum sql = Digest.BLAKE256.to_hex (Digest.BLAKE256.string sql)

let applied log =
  let replay acc (e : entry) =
    Result.bind acc (fun stack ->
        let current = List.length stack in
        match (e.direction, stack) with
        | Up, _ when e.version = current + 1 -> Ok (e :: stack)
        | Up, _ ->
            Error
              (Schema_problem.Applied_out_of_order
                 { seq = e.seq; version = e.version; current })
        | Down, _ :: rest when e.version = current -> Ok rest
        | Down, _ ->
            Error
              (Schema_problem.Reverted_out_of_order
                 { seq = e.seq; version = e.version; current }))
  in
  Result.map List.rev (List.fold_left replay (Ok []) log)

let in_code migrations version = List.nth_opt migrations (version - 1)

let problem_with migrations (e : entry) =
  match in_code migrations e.version with
  | None ->
      Some
        (Schema_problem.Missing_from_code { version = e.version; name = e.name })
  | Some (m : migration) when not (String.equal m.name e.name) ->
      Some
        (Schema_problem.Renamed
           { version = e.version; applied_as = e.name; in_code = m.name })
  | Some m when not (String.equal (checksum m.up) e.checksum) ->
      Some (Schema_problem.Edited { version = e.version; name = e.name })
  | Some _ -> None

let problems stack migrations = List.filter_map (problem_with migrations) stack

let up_step (m : migration) =
  {
    version = m.version;
    name = m.name;
    direction = Up;
    sql = m.up;
    checksum = checksum m.up;
    down = Some m.down;
  }

let down_step (m : migration) =
  {
    version = m.version;
    name = m.name;
    direction = Down;
    sql = m.down;
    checksum = checksum m.down;
    down = None;
  }

let plan ~current ~target migrations =
  let latest = List.length migrations in
  if target < 0 || target > latest then
    Error (Schema_problem.No_such_version { target; latest })
  else
    let between lo hi =
      List.filter
        (fun (m : migration) -> m.version > lo && m.version <= hi)
        migrations
    in
    Ok
      (List.map up_step (between current target)
      @ List.rev_map down_step (between target current))

let revert_edited stack migrations =
  match (List.rev stack, List.rev migrations) with
  | (top : entry) :: _, (last : migration) :: _
    when top.version = last.version
         && String.equal top.name last.name
         && not (String.equal top.checksum (checksum last.up)) ->
      Option.map
        (fun down ->
          {
            version = top.version;
            name = top.name;
            direction = Down;
            sql = down;
            checksum = checksum down;
            down = None;
          })
        top.down
  | _ :: _, _ :: _ | [], _ | _, [] -> None

(* The log. The runner owns this table; migrations never touch it. *)

let log_schema =
  {|
CREATE TABLE IF NOT EXISTS migration_log (
  seq INTEGER PRIMARY KEY,
  version INTEGER NOT NULL CHECK (version > 0),
  name TEXT NOT NULL,
  direction TEXT NOT NULL CHECK (direction IN ('up', 'down')),
  checksum TEXT NOT NULL,
  down TEXT CHECK (direction = 'up' OR down IS NULL),
  applied_at TEXT NOT NULL
) STRICT;

CREATE TRIGGER IF NOT EXISTS migration_log_no_update BEFORE UPDATE ON migration_log
  BEGIN SELECT RAISE(ABORT, 'migration_log is append-only'); END;

CREATE TRIGGER IF NOT EXISTS migration_log_no_delete BEFORE DELETE ON migration_log
  BEGIN SELECT RAISE(ABORT, 'migration_log is append-only'); END;
|}

let direction_name = function Up -> "up" | Down -> "down"

let direction_of_name = function
  | "up" -> Some Up
  | "down" -> Some Down
  | _ -> None

let direction = Ty.named "migration direction" direction_of_name direction_name

let entry =
  Ty.(
    product (fun seq version name direction checksum down applied_at ->
        Ok
          ({ seq; version; name; direction; checksum; down; applied_at }
            : entry))
    @@ proj int (fun (e : entry) -> e.seq)
    @@ proj int (fun (e : entry) -> e.version)
    @@ proj string (fun (e : entry) -> e.name)
    @@ proj direction (fun (e : entry) -> e.direction)
    @@ proj string (fun (e : entry) -> e.checksum)
    @@ proj (option string) (fun (e : entry) -> e.down)
    @@ proj time (fun (e : entry) -> e.applied_at)
    @@ proj_end)

let read_log_sql =
  Db.Sql.v
    Ty.(unit -->* entry)
    {|
      SELECT seq, version, name, direction, checksum, down, applied_at
      FROM migration_log
      ORDER BY seq
    |}

let read_log tx = Db.collect tx read_log_sql ()

let record_sql =
  Db.Sql.v
    Ty.(t6 int string direction string (option string) time -->. unit)
    {|
      INSERT INTO migration_log (
        version,
        name,
        direction,
        checksum,
        down,
        applied_at
      )
      VALUES (?, ?, ?, ?, ?, ?)
    |}

let apply tx (s : step) =
  Db.exec_script tx s.sql;
  Db.exec tx record_sql
    (s.version, s.name, s.direction, s.checksum, s.down, Ids.Time.now ())

let drop_last xs = List.rev (List.tl (List.rev xs))

let steps last ~target migrations stack =
  let kept, revert =
    match last with
    | Frozen -> (stack, [])
    | Mutable -> (
        match revert_edited stack migrations with
        | Some s -> (drop_last stack, [ s ])
        | None -> (stack, []))
  in
  match problems kept migrations with
  | _ :: _ as found -> Error found
  | [] ->
      plan ~current:(List.length kept) ~target migrations
      |> Result.map (fun planned -> revert @ planned)
      |> Result.map_error (fun p -> [ p ])

let log_migrated ~target = function
  | [] -> ()
  | _ :: _ as steps ->
      Log.info (fun m ->
          m "migrated the database"
            ~tags:
              Logs.Tag.(
                empty |> add version_field target
                |> add steps_field (List.length steps)))

let log_table_sql =
  Db.Sql.v
    Ty.(unit -->? string)
    {|
      SELECT name
      FROM sqlite_schema
      WHERE type = 'table'
        AND name = 'migration_log'
    |}

let pending tx last ~target migrations =
  match applied (read_log tx) with
  | Error p -> Error [ p ]
  | Ok stack -> steps last ~target migrations stack

let is_current tx last ~target migrations =
  Option.is_some (Db.find_opt tx log_table_sql ())
  &&
  match pending tx last ~target migrations with
  | Ok [] -> true
  | Ok (_ :: _) | Error _ -> false

let migrate db last ~target migrations =
  Db.write db (fun tx ->
      Db.exec_script tx log_schema;
      pending tx last ~target migrations
      |> Result.map (fun steps ->
          List.iter (apply tx) steps;
          steps))
  |> Result.map (log_migrated ~target)

(* Takes the write lock only when there is something to change, so opening a
   database doesn't wait for whoever is writing to it. *)
let run db last ~target migrations =
  if Db.read db (fun tx -> is_current tx last ~target migrations) then Ok ()
  else migrate db last ~target migrations
