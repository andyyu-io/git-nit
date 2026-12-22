(* How a database's applied migrations disagree with the code's. *)

type t =
  | Applied_out_of_order of { seq : int; version : int; current : int }
      (** An up in the log that isn't the next version. *)
  | Reverted_out_of_order of { seq : int; version : int; current : int }
      (** A down in the log that isn't the current version. *)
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
      Format.asprintf "version %d (%a) is applied but isn't in the code" version
        Code.string name
  | Renamed { version; applied_as; in_code } ->
      Format.asprintf "version %d was applied as %a but is %a in the code"
        version Code.string applied_as Code.string in_code
  | Edited { version; name } ->
      Format.asprintf "version %d (%a) was edited after it was applied" version
        Code.string name
  | No_such_version { target; latest } ->
      Format.asprintf "no version %d: the versions are 0 to %d" target latest

(* Its code as [problem], its facts, and its message. *)
let json problem : Yojson.Safe.t =
  let int name n = (name, `Int n) in
  let text name s = (name, `String s) in
  let fields =
    match problem with
    | Applied_out_of_order { seq; version; current } ->
        [
          text "problem" "applied_out_of_order";
          int "seq" seq;
          int "version" version;
          int "current" current;
        ]
    | Reverted_out_of_order { seq; version; current } ->
        [
          text "problem" "reverted_out_of_order";
          int "seq" seq;
          int "version" version;
          int "current" current;
        ]
    | Missing_from_code { version; name } ->
        [
          text "problem" "missing_from_code";
          int "version" version;
          text "name" name;
        ]
    | Renamed { version; applied_as; in_code } ->
        [
          text "problem" "renamed";
          int "version" version;
          text "applied_as" applied_as;
          text "in_code" in_code;
        ]
    | Edited { version; name } ->
        [ text "problem" "edited"; int "version" version; text "name" name ]
    | No_such_version { target; latest } ->
        [
          text "problem" "no_such_version";
          int "target" target;
          int "latest" latest;
        ]
  in
  `Assoc (fields @ [ text "message" (message problem) ])
