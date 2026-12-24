open Model
open Storage
open Types

type t = {
  repo : Git.repo;
  store : Store.t;
  actor : author;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
  stdenv : Eio_unix.Stdenv.base;
}

let make ~repo ~store ~actor ~clock ~stdenv =
  { repo; store; actor; clock; stdenv }

let repo t = t.repo
let actor t = t.actor
let actor_name t = t.actor.name
let clock t = t.clock
let stdenv t = t.stdenv
let with_repo t repo = { t with repo }
let with_actor t actor = { t with actor }

(* Record the kind the actor acts as the first time their name acts; fail if
   it acted as the other kind before. *)
let claim_kind tx (actor : author) =
  match (Store.Authors.kind tx actor.name, actor.kind) with
  | None, _ -> Store.Authors.insert tx actor
  | Some `Person, `Person | Some `Agent, `Agent -> ()
  | Some ((`Person | `Agent) as acted_as), claimed ->
      Error.fail
        (Author_kind_mismatch { author = actor.name; acted_as; claimed })

let read t f = Store.read t.store f
let write t f = Store.write t.store f

let act session f =
  write session @@ fun tx ->
  claim_kind tx session.actor;
  f tx

let done_to rid session =
  Logs.Tag.(empty |> add Log.review rid |> add Log.actor session.actor.name)
