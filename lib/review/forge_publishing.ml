open Model
open Storage
open Types

(* The path a forge knows a file by, its name at the head, and the hunks of its
   diff. *)
let diff_of cx (patchset : patchset) (side : Side.t) path =
  let repo = Context.repo cx in
  let from = patchset.base and to_ = patchset.head in
  let renames = Git.renames repo ~from ~to_ in
  let from_path, to_path =
    match side with
    | `Old -> (path, List.assoc_opt path renames |> Option.value ~default:path)
    | `New ->
        let was =
          renames
          |> List.find_map @@ fun (old_path, new_path) ->
             if Path.equal new_path path then Some old_path else None
        in
        (Option.value was ~default:path, path)
  in
  (to_path, Git.diff_hunks repo ~from ~to_ ~from_path ~to_path)

(* The path a forge knows lines of a patchset by, if it takes a comment on
   them. *)
let forge_path cx forge patchset side path lines =
  let (module Provider : Forge.Provider.S) = Forge.provider forge in
  let forge_path, hunks = diff_of cx patchset side path in
  let is_shown =
    match Provider.commentable with
    | Any -> true
    | Shown { context } -> Shown_lines.has ~context hunks side lines
  in
  if is_shown then forge_path else Error.fail (Lines_not_in_diff (path, lines))

let require_commentable cx forge patchset (t : New_thread.t) =
  ignore (forge_path cx forge patchset t.side t.path t.lines : Path.t)

(* A fence longer than any run of backticks in the text. *)
let fence text =
  let longest, _ =
    String.fold_left
      (fun (longest, run) c ->
        let run = if c = '`' then run + 1 else 0 in
        (max longest run, run))
      (0, 0) text
  in
  String.make (max 3 (longest + 1)) '`'

let written ~body ~suggestion =
  match suggestion with
  | None -> body
  | Some lines ->
      let fence = fence lines in
      Format.asprintf {|%s

%ssuggestion
%s
%s|} body fence lines fence

(* What a draft asks of the forge. *)

type reply = { to_ : string; text : string }
type change = { entry : Draft_entry_id.t; thread : string; is_resolved : bool }

type request = {
  threads : Forge.Provider.new_thread list;
  replies : reply list;
  changes : change list;
}

let new_thread cx forge ~anchor (latest : patchset) (e : Store.Drafts.row)
    (t : New_thread.t) : Forge.Provider.new_thread =
  let made_on = Published.Patchset e.patchset in
  match (anchor ~made_on ~side:t.side ~path:t.path t.lines : anchor) with
  | `Outdated -> Error.fail (Drafted_lines_gone (e.id, t.path))
  | `Current (l : current_lines) | `Modified l ->
      let lines : Line_range.t = { first = l.line_start; last = l.line_end } in
      {
        path = forge_path cx forge latest t.side l.path lines;
        side = t.side;
        lines;
        body = written ~body:t.body ~suggestion:t.suggestion;
      }

let published_thread (review : Store.Reviews.row) contents tn =
  Published.find_thread contents tn
  |> Error.or_fail (Thread_not_found (review.id, tn))

let request cx (review : Store.Reviews.row) forge entries =
  let patchsets, contents, forge_thread =
    Context.read cx @@ fun tx ->
    let contents = Mirror.read tx review in
    ( Store.Patchsets.all tx review.id,
      contents,
      contents.threads
      |> List.map @@ fun (t : Published.thread) ->
         (t.n, Mirror.forge_thread tx review.id t.n) )
  in
  let thread tn =
    let t = published_thread review contents tn in
    (t, List.assoc tn forge_thread)
  in
  let latest = Patchset.latest patchsets in
  let anchor = Snapshot.anchors cx review patchsets in
  let threads =
    entries
    |> List.filter_map @@ fun (e : Store.Drafts.row) ->
       match e.action with
       | `Start_thread s -> Some (new_thread cx forge ~anchor latest e s.thread)
       | `Reply _ | `Set_state _ -> None
  in
  let replies =
    entries
    |> List.filter_map @@ fun (e : Store.Drafts.row) ->
       match e.action with
       | `Start_thread _ | `Set_state { body = None; _ } -> None
       | `Reply r ->
           let _, to_ = thread r.thread in
           let text = written ~body:r.body ~suggestion:r.suggestion in
           Some { to_; text }
       | `Set_state { thread = tn; body = Some text; state = _ } ->
           let _, to_ = thread tn in
           Some { to_; text }
  in
  let changes =
    entries
    |> List.filter_map @@ fun (e : Store.Drafts.row) ->
       match e.action with
       | `Start_thread _ | `Reply _ -> None
       | `Set_state c ->
           let published, thread = thread c.thread in
           let is_resolved =
             match c.state with
             | `Resolved -> true
             | `Open -> false
             | `Addressed ->
                 Error.fail
                   (Invalid_thread_transition
                      (c.thread, published.state, `Addressed))
           in
           Some { entry = e.id; thread; is_resolved }
  in
  (latest, { threads; replies; changes })

(* Publishing *)

type target = {
  cx : Context.t;
  review : Store.Reviews.row;
  provider : (module Forge.Provider.S);
  proc : Forge.Provider.proc;
  dir : Path.t;
  number : int;
}

let actor t = Context.actor_name t.cx

let recorded t =
  Context.read t.cx (fun tx -> Store.Forge_drafts.all tx t.review.id)
  |> List.find_opt @@ fun (d : Store.Forge_drafts.row) ->
     Author.equal d.author (actor t)

let forget t =
  Context.write t.cx @@ fun tx ->
  Store.Forge_drafts.delete tx t.review.id ~author:(actor t)

(* Finish with a draft whose submit was cut off. If the forge published it, the
   sync clears it from here. *)
let settle t =
  match recorded t with
  | None -> ()
  | Some _ ->
      Pull_requests.sync_published t.cx t.review.id;
      if Option.is_none (recorded t) then
        Error.fail (Published_already t.review.id)

(* Make way for a draft on the forge: ours, left by a submit cut off, is
   discarded, but not one the person started there. *)
let clear_forge_draft t =
  let (module Provider) = t.provider in
  let recorded = recorded t in
  Provider.own_draft t.proc ~dir:t.dir t.number
  |> Option.iter @@ fun (found : Forge.Provider.own_draft) ->
     match recorded with
     | Some ours when String.equal ours.forge_id found.id ->
         Provider.discard_draft t.proc ~dir:t.dir found.id
     | Some _ | None -> Error.fail (Forge_draft_exists found.url)

(* The review it became, by the forge's id. *)
let publish_written t ~head ~started_at request verdict ~body =
  let (module Provider) = t.provider in
  clear_forge_draft t;
  let draft =
    Provider.start_draft t.proc ~dir:t.dir t.number ~head request.threads
  in
  Context.write t.cx (fun tx ->
      Store.Forge_drafts.set tx t.review.id
        { author = actor t; forge_id = draft; started_at });
  match
    request.replies
    |> List.iter (fun r ->
        Provider.draft_reply t.proc ~dir:t.dir ~draft ~thread:r.to_ r.text);
    Provider.publish_draft t.proc ~dir:t.dir draft verdict ~body
  with
  | () ->
      Context.write t.cx (fun tx ->
          Pull_requests.clear_published tx t.review.id
            { author = actor t; forge_id = draft; started_at });
      draft
  | exception (Error.Error _ as failure) ->
      (* If it can't be discarded, it may have been published: the record of it
         stays, for {!settle}. *)
      (match Provider.discard_draft t.proc ~dir:t.dir draft with
      | () -> forget t
      | exception Error.Error _ -> ());
      raise failure

let apply_change t (c : change) =
  let (module Provider) = t.provider in
  Provider.set_resolved t.proc ~dir:t.dir ~thread:c.thread c.is_resolved;
  Context.write t.cx @@ fun tx ->
  ignore (Store.Drafts.delete tx t.review.id ~author:(actor t) c.entry : bool)

(* What was published is there whether or not we can read it back now. *)
let read_back t =
  match Pull_requests.sync_published t.cx t.review.id with
  | () -> ()
  | exception Error.Error e ->
      Log.warn (fun m ->
          m
            (Format.asprintf "couldn't read back what was published: %s"
               (Error.message e))
            (Context.done_to t.review.id t.cx []))

let publish_draft t forge verdict ~body : Published.outcome =
  settle t;
  let rid = t.review.id in
  let started_at = Time.now () in
  let entries =
    Context.read t.cx (fun tx -> Store.Drafts.list tx rid ~author:(actor t))
  in
  Rules.require_submittable rid ~entries:(List.length entries) ~body verdict;
  let latest, request = request t.cx t.review forge entries in
  let is_written =
    match (request, verdict, body) with
    | { threads = []; replies = []; changes = _ }, `Comment, None -> false
    | _, (`Comment | `Approve | `Request_changes), _ -> true
  in
  let published =
    if is_written then
      Some
        (publish_written t ~head:latest.head ~started_at request verdict ~body)
    else None
  in
  let failure =
    match List.iter (apply_change t) request.changes with
    | () -> None
    | exception (Error.Error _ as failure) -> Some failure
  in
  read_back t;
  Option.iter raise failure;
  let batch =
    Option.bind published @@ fun id ->
    Context.read t.cx (fun tx -> Mirror.batch_no tx t.review id)
  in
  { batch; entries = List.length entries; conflicts = []; failures = [] }

(* One at a time: a second would take the first's draft on the forge for one
   left behind. *)
let publishing = Eio.Mutex.create ()

let publish cx review ({ forge; number; _ } : pull_request) verdict ~body =
  let t =
    {
      cx;
      review;
      provider = Forge.provider forge;
      proc = Eio.Stdenv.process_mgr (Context.stdenv cx);
      dir = Git.root (Context.repo cx);
      number;
    }
  in
  Eio.Mutex.use_ro publishing (fun () -> publish_draft t forge verdict ~body)
