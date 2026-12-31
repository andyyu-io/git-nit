open Model
open Types

type reader = { commit : Oid.t; process : Coprocess.t }

type t = {
  start : Oid.t -> Coprocess.t;
  lock : Eio.Mutex.t;
  mutable latest : reader option;
}

let make ~sw proc ~git_dir =
  let start commit =
    Format.asprintf "--git-dir=%a" Path.pp git_dir :: Attributes.command commit
    |> Coprocess.make ~sw proc
  in
  { start; lock = Eio.Mutex.create (); latest = None }

let process_for t commit =
  match t.latest with
  | Some latest when Oid.equal latest.commit commit -> latest.process
  | (Some _ | None) as earlier ->
      Option.iter (fun { process; _ } -> Coprocess.stop process) earlier;
      let process = t.start commit in
      t.latest <- Some { commit; process };
      process

let field answers =
  let text = Eio.Buf_read.take_while (fun c -> c <> '\000') answers in
  Eio.Buf_read.char '\000' answers;
  text ^ "\000"

let answer answers =
  Attributes.names
  |> List.concat_map (fun _ -> List.init 3 (fun _ -> field answers))
  |> String.concat ""

let read t commit path =
  let out =
    Eio.Mutex.use_ro t.lock @@ fun () ->
    Coprocess.ask (process_for t commit)
      (Format.asprintf "%a\000" Path.pp path)
      answer
  in
  Attributes.parse out path
