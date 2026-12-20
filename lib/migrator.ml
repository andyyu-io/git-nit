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

type problem =
  | Applied_out_of_order of { seq : int; version : int; current : int }
  | Reverted_out_of_order of { seq : int; version : int; current : int }
  | Missing_from_code of { version : int; name : string }
  | Renamed of { version : int; applied_as : string; in_code : string }
  | Edited of { version : int; name : string }
  | No_such_version of { target : int; latest : int }

let message = function
  | Applied_out_of_order { seq; version; current } ->
      Format.asprintf "log entry %d applies version %d on top of version %d" seq
        version current
  | Reverted_out_of_order { seq; version; current } ->
      Format.asprintf
        "log entry %d reverts version %d but version %d is current" seq version
        current
  | Missing_from_code { version; name } ->
      Format.asprintf "version %d (%s) is applied but isn't in the code" version
        name
  | Renamed { version; applied_as; in_code } ->
      Format.asprintf "version %d was applied as %s but is %s in the code"
        version applied_as in_code
  | Edited { version; name } ->
      Format.asprintf "version %d (%s) was edited after it was applied" version
        name
  | No_such_version { target; latest } ->
      Format.asprintf "no version %d: the versions are 0 to %d" target latest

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
              (Applied_out_of_order
                 { seq = e.seq; version = e.version; current })
        | Down, _ :: rest when e.version = current -> Ok rest
        | Down, _ ->
            Error
              (Reverted_out_of_order
                 { seq = e.seq; version = e.version; current }))
  in
  Result.map List.rev (List.fold_left replay (Ok []) log)

let in_code migrations version = List.nth_opt migrations (version - 1)

let problem_with migrations (e : entry) =
  match in_code migrations e.version with
  | None -> Some (Missing_from_code { version = e.version; name = e.name })
  | Some (m : migration) when not (String.equal m.name e.name) ->
      Some
        (Renamed { version = e.version; applied_as = e.name; in_code = m.name })
  | Some m when not (String.equal (checksum m.up) e.checksum) ->
      Some (Edited { version = e.version; name = e.name })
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
    Error (No_such_version { target; latest })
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
  {|CREATE TABLE IF NOT EXISTS migration_log (
  seq INTEGER PRIMARY KEY,
  version INTEGER NOT NULL CHECK (version > 0),
  name TEXT NOT NULL,
  direction TEXT NOT NULL CHECK (direction IN ('up', 'down')),
  checksum TEXT NOT NULL,
  down TEXT CHECK (direction = 'up' OR down IS NULL),
  applied_at TEXT NOT NULL) STRICT;
CREATE TRIGGER IF NOT EXISTS migration_log_no_update BEFORE UPDATE ON migration_log
  BEGIN SELECT RAISE(ABORT, 'migration_log is append-only'); END;
CREATE TRIGGER IF NOT EXISTS migration_log_no_delete BEFORE DELETE ON migration_log
  BEGIN SELECT RAISE(ABORT, 'migration_log is append-only'); END;|}

let direction_name = function Up -> "up" | Down -> "down"

let direction_of_name = function
  | "up" -> Up
  | "down" -> Down
  | other -> Format.kasprintf failwith "unknown migration direction: %s" other

let read_log_sql =
  Db.Sql.v
    "SELECT seq, version, name, direction, checksum, down, applied_at FROM \
     migration_log ORDER BY seq"

let read_log db =
  Db.query db read_log_sql [] (fun r : entry ->
      {
        seq = Db.Col.int r 0;
        version = Db.Col.int r 1;
        name = Db.Col.text r 2;
        direction = direction_of_name (Db.Col.text r 3);
        checksum = Db.Col.text r 4;
        down = Db.Col.text_opt r 5;
        applied_at = Ids.Time.of_string (Db.Col.text r 6);
      })

let record_sql =
  Db.Sql.v
    "INSERT INTO migration_log (version, name, direction, checksum, down, \
     applied_at) VALUES (?, ?, ?, ?, ?, ?)"

let apply db (s : step) =
  Db.exec_script db s.sql;
  Db.exec db record_sql
    [
      Db.Param.int s.version;
      Db.Param.text s.name;
      Db.Param.text (direction_name s.direction);
      Db.Param.text s.checksum;
      Db.Param.opt Db.Param.text s.down;
      Db.Param.text (Ids.Time.to_string (Ids.Time.now ()));
    ]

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

let run db last ~target migrations =
  Db.immediate db (fun () ->
      Db.exec_script db log_schema;
      match applied (read_log db) with
      | Error p -> Error [ p ]
      | Ok stack ->
          steps last ~target migrations stack
          |> Result.map (List.iter (apply db)))
