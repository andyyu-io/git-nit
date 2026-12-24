open Model

type t =
  | Everything
  | Query of { source : string; expression : Ast.expression }

let everything = Everything

(* query-json lays its messages out over several lines. *)
let one_line message =
  String.split_on_char '\n' message
  |> List.concat_map (String.split_on_char ' ')
  |> List.filter (fun word -> word <> "")
  |> String.concat " "

let parse source =
  match Core.parse ~colorize:false source with
  | Ok expression -> Ok (Query { source; expression })
  | Error reason -> Error (one_line reason)

let pp ppf = function
  | Everything -> Format.pp_print_string ppf "true"
  | Query { source; expression = _ } -> Format.pp_print_string ppf source

let is_true : Yojson.Safe.t -> bool = function
  | `Null | `Bool false -> false
  | _ -> true

let passes filter event =
  match filter with
  | Everything -> true
  | Query { source; expression } -> (
      let json = Api_j.string_of_watch_event event |> Yojson.Safe.from_string in
      match
        Interpreter.execute ~colorize:false ~verbose:false expression json
      with
      | Ok results -> List.exists is_true results
      | Error reason ->
          Error.fail
            (Event_filter_failed { filter = source; reason = one_line reason }))
