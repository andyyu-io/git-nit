open Model
open Storage
open Types

type t = Context.t

let git_user repo =
  match Git.user_name repo with
  | Some name -> Author.of_string name
  | None -> Error.fail No_author

let actor_of repo : Identity.t -> author = function
  | Named author -> author
  | Git_user -> { name = git_user repo; kind = `Person }

let actor = Context.actor
let acting_as = Context.with_actor
let authors session = Store.read (Context.store session) Store.Authors.all

let with_open (stdenv : Eio_unix.Stdenv.base) ~dir ~actor f =
  let repo = Git.discover (Eio.Stdenv.process_mgr stdenv) dir in
  let actor = actor_of repo actor in
  Eio.Switch.run @@ fun sw ->
  let database = Store.path ~common_dir:(Git.common_dir repo) in
  let store =
    Store.open_ ~sw ~stdenv:(stdenv :> Caqti_eio.stdenv) database Frozen
  in
  Log.debug (fun m ->
      m "opened the repository"
        ~tags:
          Logs.Tag.(
            empty
            |> add Log.root (Git.root repo)
            |> add Log.database database |> add Log.actor actor.name));
  Fun.protect ~finally:(fun () -> Store.close store) @@ fun () ->
  let clock = Eio.Stdenv.clock stdenv in
  f (Context.make ~repo ~store ~actor ~clock ~stdenv)
