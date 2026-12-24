type field = Field : 'a Logs.Tag.def * 'a -> field

let tags_of fields =
  fields
  |> List.fold ~init:Logs.Tag.empty @@ fun tags (Field (tag, value)) ->
     Logs.Tag.add tag value tags

type log = ((string -> field list -> unit) -> unit) -> unit

module type SOURCE = sig
  val msg : Logs.level -> log
  val app : log
  val err : log
  val warn : log
  val info : log
  val debug : log
end

(* The sources made here, as opposed to those of the libraries we use. *)
let sources = ref []

let source name ~doc : (module SOURCE) =
  let made = Logs.Src.create name ~doc in
  sources := made :: !sources;
  let module Log = (val Logs.src_log made) in
  (module struct
    let msg level f =
      Log.msg level @@ fun m ->
      f (fun message fields -> m "%s" message ~tags:(tags_of fields))

    let app = msg App
    let err = msg Error
    let warn = msg Warning
    let info = msg Info
    let debug = msg Debug
  end)

(* A tag's set gives its value back only to its own definition, so each is kept
   with how to write it. *)
type known = Known : 'a Logs.Tag.def * ('a -> Yojson.Safe.t) -> known

let fields = ref []
let reserved = [ "time"; "level"; "source"; "message" ]

(* A string as it is if it reads as one word, else quoted. *)
let plain = function
  | `String s
    when s <> ""
         && String.for_all
              (function
                | '\000' .. ' ' | '"' | '=' | '\127' -> false | _ -> true)
              s ->
      s
  | json -> Yojson.Safe.to_string json

let field name ~doc to_json =
  if List.mem name reserved then
    Format.kasprintf invalid_arg "Logging.field: every line has a %s" name;
  let pp ppf value = Format.pp_print_string ppf (plain (to_json value)) in
  let tag = Logs.Tag.def name ~doc pp in
  fields := Known (tag, to_json) :: !fields;
  fun value -> Field (tag, value)

let string name ~doc = field name ~doc (fun s -> `String s)
let path name ~doc = field name ~doc (fun path -> `String (Path.to_string path))
let int name ~doc = field name ~doc (fun n -> `Int n)

let duration =
  field "duration_us" ~doc:"How long it took, in microseconds." @@ fun span ->
  `Int (Float.to_int (Mtime.Span.to_float_ns span /. 1e3))

let error =
  field "error" ~doc:"The exception it failed with." @@ fun e ->
  `String (Printexc.to_string e)

let stopwatch () =
  let counter = Mtime_clock.counter () in
  fun () -> Mtime_clock.count counter

let context : Logs.Tag.set Eio.Fiber.key = Eio.Fiber.create_key ()

(* Logs can come from outside an event loop, or from a system thread. *)
let current_fields () =
  match Eio.Fiber.get context with
  | Some tags -> tags
  | None | (exception Effect.Unhandled _) -> Logs.Tag.empty

let union outer inner =
  Logs.Tag.fold
    (fun (V (def, value)) tags -> Logs.Tag.add def value tags)
    inner outer

let with_fields fields f =
  Eio.Fiber.with_binding context (union (current_fields ()) (tags_of fields)) f

let json_of_tag tags (Logs.Tag.V (def, value)) =
  let written (Known (known, to_json)) =
    if String.equal (Logs.Tag.name known) (Logs.Tag.name def) then
      Option.map to_json (Logs.Tag.find known tags)
    else None
  in
  let json =
    match List.find_map written !fields with
    | Some json -> json
    | None -> `String (Format.asprintf "%a" (Logs.Tag.printer def) value)
  in
  (Logs.Tag.name def, json)

type format = Text | Json

type line = {
  time : string;
  level : Logs.level;
  source : string;
  message : string;
  fields : (string * Yojson.Safe.t) list;
}

let level_style : Logs.level -> Fmt.style = function
  | App -> `Cyan
  | Error -> `Red
  | Warning -> `Yellow
  | Info -> `Blue
  | Debug -> `Green

let text style line =
  let pp ppf () =
    Fmt.set_style_renderer ppf style;
    Format.fprintf ppf "%s %a %s: %s" line.time
      (Fmt.styled (level_style line.level) Fmt.string)
      (String.uppercase_ascii (Logs.level_to_string (Some line.level)))
      line.source line.message;
    line.fields
    |> List.iter @@ fun (name, value) ->
       Format.fprintf ppf " %s=%s" name (plain value)
  in
  Format.asprintf "%a" pp ()

let json line =
  `Assoc
    ([
       ("time", `String line.time);
       ("level", `String (Logs.level_to_string (Some line.level)));
       ("source", `String line.source);
       ("message", `String line.message);
     ]
    @ line.fields)
  |> Yojson.Safe.to_string

let reporter write to_string =
  let report source level ~over k msgf =
    msgf @@ fun ?header:_ ?(tags = Logs.Tag.empty) message ->
    Format.kasprintf
      (fun message ->
        let tags = union (current_fields ()) tags in
        {
          time = Ptime.to_rfc3339 ~frac_s:3 ~tz_offset_s:0 (Ptime_clock.now ());
          level;
          source = Logs.Src.name source;
          message;
          fields =
            Logs.Tag.fold
              (fun tag fields -> json_of_tag tags tag :: fields)
              tags []
            |> List.rev;
        }
        |> to_string |> write;
        over ();
        k ())
      message
  in
  { Logs.report }

let write_stderr line =
  prerr_string line;
  prerr_char '\n';
  flush stderr

let at_most_warnings : Logs.level option -> Logs.level option = function
  | Some (Info | Debug) -> Some Warning
  | (None | Some (App | Error | Warning)) as level -> level

let setup ?(write = write_stderr) format level =
  Fmt_tty.setup_std_outputs ();
  Logs_threaded.enable ();
  Logs.set_level (at_most_warnings level);
  List.iter (fun source -> Logs.Src.set_level source level) !sources;
  Logs.set_reporter
    (reporter write
       (match format with
       | Text -> text (Fmt.style_renderer Fmt.stderr)
       | Json -> json))
