open Model
open Types

module Log =
  (val Logging.source "git-nit.git-objects" ~doc:"The git objects that are read")

let request_field = Logging.string "request" ~doc:"What git was asked."

type t = Coprocess.t

let make ~sw proc ~git_dir =
  Coprocess.make ~sw proc
    [
      Format.asprintf "--git-dir=%a" Path.pp git_dir;
      "cat-file";
      "--batch-command";
    ]

type header = { id : string; size : int }

let header answers =
  let line = Eio.Buf_read.line answers in
  match String.split_on_char ' ' line with
  | [ _; ("missing" | "ambiguous") ] -> None
  | [ id; _; size ] -> Some { id; size = int_of_string size }
  | _ -> Format.kasprintf failwith "git cat-file printed %S" line

let contents answers =
  header answers
  |> Option.map @@ fun { id; size } ->
     let text = Cstruct.create size in
     Eio.Flow.read_exact (Eio.Buf_read.as_flow answers) text;
     Eio.Buf_read.char '\n' answers;
     (id, Cstruct.to_string text)

type _ request =
  | Info : string -> header request
  | Contents : string -> (string * string) request

let name : type a. a request -> string = function
  | Info name | Contents name -> name

let encode : type a. a request -> string = function
  | Info name -> Format.asprintf "info %s\n" name
  | Contents name -> Format.asprintf "contents %s\n" name

let decode : type a. a request -> Eio.Buf_read.t -> a option = function
  | Info _ -> header
  | Contents _ -> contents

let ask t request =
  if String.contains (name request) '\n' then None
  else
    let text = encode request in
    let elapsed = Logging.stopwatch () in
    let answer = Coprocess.ask t text (decode request) in
    Log.debug (fun m ->
        m "read an object"
          [ request_field (String.trim text); Logging.duration (elapsed ()) ]);
    answer

let commit_exists t oid =
  ask t (Info (Format.asprintf "%a^{commit}" Oid.pp oid)) |> Option.is_some

let blob t id =
  ask t (Contents (Format.asprintf "%a^{blob}" Blob_id.pp id))
  |> Option.map @@ fun (_, text) -> text

type entry = { mode : string; id : string }

let hex bytes =
  String.to_seq bytes
  |> Seq.map (fun c -> Format.asprintf "%02x" (Char.code c))
  |> List.of_seq |> String.concat ""

let find_in_tree (tree, text) name =
  let id_length = String.length tree / 2 in
  let rec find at =
    if at >= String.length text then None
    else
      let space = String.index_from text at ' ' in
      let nul = String.index_from text space '\000' in
      let id_at = nul + 1 in
      if String.equal (String.sub text (space + 1) (nul - space - 1)) name then
        Some
          {
            mode = String.sub text at (space - at);
            id = hex (String.sub text id_at id_length);
          }
      else find (id_at + id_length)
  in
  find 0

let tree t name = ask t (Contents (Format.asprintf "%s^{tree}" name))
let is_tree { mode; _ } = String.equal mode "40000"

let entry t commit path =
  let rec walk name = function
    | [] -> None
    | component :: rest -> (
        let found =
          Option.bind (tree t name) @@ fun tree -> find_in_tree tree component
        in
        match (found, rest) with
        | None, _ | Some _, [] -> found
        | Some entry, _ :: _ when is_tree entry -> walk entry.id rest
        | Some _, _ :: _ -> None)
  in
  Path.to_string path |> String.split_on_char '/' |> walk (Oid.to_string commit)
