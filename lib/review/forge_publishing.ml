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
  if is_shown then Some forge_path else None

let require_commentable cx forge patchset (t : New_thread.t) =
  if Option.is_none (forge_path cx forge patchset t.side t.path t.lines) then
    Error.fail (Lines_not_in_diff (t.path, t.lines))

(* What a draft asks of the forge. *)

type reply = { to_ : Forge_thread_id.t; text : string }

type change = {
  entry : Draft_entry_id.t;
  wanted : state_change;
  thread : Forge_thread_id.t;
  resolution : Forge.Provider.resolution;
}

type request = {
  threads : Forge.Provider.new_thread list;
  replies : reply list;
  changes : change list;
}

let new_thread cx forge ~anchor latest (e : Store.Drafts.row) :
    Forge.Provider.new_thread option =
  match e.action with
  | `Reply _ | `Set_state _ -> None
  | `Start_thread { thread = t; quoted = _ } -> (
      let gone : Error.t = Drafted_lines_gone (e.id, t.path) in
      let made_on = Published.Patchset e.patchset in
      match (anchor ~made_on ~side:t.side ~path:t.path t.lines : anchor) with
      | `Outdated -> Error.fail gone
      | `Current (l : current_lines) | `Modified l ->
          let lines : Line_range.t =
            { first = l.line_start; last = l.line_end }
          in
          let path =
            forge_path cx forge latest t.side l.path lines |> Error.or_fail gone
          in
          let body = Sent_draft.text e.action |> Option.get in
          Some { path; side = t.side; lines; body })

let reply ~forge_thread (e : Store.Drafts.row) =
  match e.action with
  | `Start_thread _ -> None
  | `Reply { thread; _ } | `Set_state { thread; _ } ->
      Sent_draft.text e.action
      |> Option.map @@ fun text -> { to_ = forge_thread thread; text }

let change (review : Store.Reviews.row) contents ~forge_thread
    (e : Store.Drafts.row) =
  match e.action with
  | `Start_thread _ | `Reply _ -> None
  | `Set_state wanted ->
      let resolution : Forge.Provider.resolution =
        match wanted.state with
        | `Resolved -> Resolve
        | `Open -> Reopen
        | `Addressed ->
            let t = Published.require_thread review.id contents wanted.thread in
            Error.fail
              (Invalid_thread_transition (wanted.thread, t.state, `Addressed))
      in
      Some
        {
          entry = e.id;
          wanted;
          thread = forge_thread wanted.thread;
          resolution;
        }

let request cx (review : Store.Reviews.row) forge patchsets entries =
  let contents, forge_threads =
    Context.read cx @@ fun tx ->
    (Mirror.read tx review, Mirror.forge_threads tx review.id)
  in
  (* A thread deleted on the forge keeps its number, but can't be written on. *)
  let forge_thread tn =
    let t = Published.require_thread review.id contents tn in
    List.assoc t.n forge_threads
  in
  let anchor = Snapshot.anchors cx review patchsets in
  let latest = Patchset.latest patchsets in
  {
    threads = List.filter_map (new_thread cx forge ~anchor latest) entries;
    replies = List.filter_map (reply ~forge_thread) entries;
    changes = List.filter_map (change review contents ~forge_thread) entries;
  }

(* Publishing *)

type target = {
  cx : Context.t;
  review : Store.Reviews.row;
  forge : forge_kind;
  number : int;
}

type submit = { verdict : Verdict.t; body : string option }

let actor t = Context.actor_name t.cx
let ask t f = Forge_call.ask t.cx t.forge f

let recorded t =
  Context.read t.cx (fun tx -> Store.Forge_drafts.all tx t.review.id)
  |> List.find_opt @@ fun (d : Store.Forge_drafts.row) ->
     Author.equal d.author (actor t)

let forget t =
  Context.write t.cx @@ fun tx ->
  Store.Forge_drafts.delete tx t.review.id ~author:(actor t)

let drafted t =
  Context.read t.cx (fun tx ->
      Store.Drafts.list tx t.review.id ~author:(actor t))

(* Whether a submit is another try at one that did publish, not a new one of
   what was drafted since. *)
let is_repeat t (d : Store.Forge_drafts.row) { verdict; body } =
  verdict = d.verdict
  && Option.equal String.equal body d.body
  &&
  match (verdict, body) with
  | `Comment, None -> drafted t = []
  | (`Comment | `Approve | `Request_changes), _ -> true

(* Finish with a draft whose submit never heard what became of it. A sync, here
   or since, clears what was published. *)
let settle t submit =
  let settle_published (d : Store.Forge_drafts.row) =
    let is_repeat = is_repeat t d submit in
    forget t;
    if is_repeat then Error.fail (Published_already t.review.id)
  in
  match recorded t with
  | None | Some { forge_id = None; published_at = None; _ } -> ()
  | Some ({ published_at = Some _; _ } as d) -> settle_published d
  | Some { forge_id = Some _; published_at = None; _ } -> (
      Pull_requests.sync_published t.cx t.review.id;
      match recorded t with
      | Some ({ published_at = Some _; _ } as d) -> settle_published d
      | Some { published_at = None; _ } | None -> ())

(* Forges can write line endings their own way. *)
let is_same_text a b =
  let plain text =
    String.split_on_char '\r' text |> String.concat "" |> String.trim
  in
  String.equal (plain a) (plain b)

(* Whether all that is in a draft on the forge is what we sent there: the
   person can have added to it since, or started it. *)
let is_ours t (found : Forge.Provider.own_draft) =
  match recorded t with
  | None -> false
  | Some { forge_id; _ } ->
      let sent =
        Context.read t.cx @@ fun tx ->
        Store.Forge_drafts.entries tx t.review.id ~author:(actor t)
      in
      Option.fold forge_id ~none:true ~some:(Forge_review_id.equal found.id)
      && Option.is_none found.note
      && found.comments
         |> List.for_all @@ fun comment ->
            sent
            |> List.exists @@ fun (e : Store.Forge_drafts.entry) ->
               is_same_text e.text comment

(* Make way for a draft on the forge: discard one of ours, left by a submit cut
   off. *)
let clear_forge_draft t =
  ask t @@ fun (module Provider) proc ~dir ->
  Provider.own_draft proc ~dir t.number
  |> Option.iter @@ fun (found : Forge.Provider.own_draft) ->
     if is_ours t found then Provider.discard_draft proc ~dir t.number found.id
     else Error.fail (Forge_draft_exists found.url)

(* What has a text is written there; an entry's id tells which. *)
let sent_entries entries =
  entries
  |> List.filter_map @@ fun (e : Store.Drafts.row) ->
     Sent_draft.text e.action
     |> Option.map @@ fun text : Store.Forge_drafts.entry -> { id = e.id; text }

(* Whatever goes wrong here, it isn't the submit. *)
let sync_quietly t =
  let warn reason =
    Log.warn (fun m ->
        m
          (Format.asprintf "couldn't read back what was published: %s" reason)
          (Context.done_to t.review.id t.cx []))
  in
  match Pull_requests.sync_published t.cx t.review.id with
  | () -> ()
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception Error.Error e -> warn (Error.message e)
  | exception e -> warn (Printexc.to_string e)

let finish_published t draft =
  Context.write t.cx (fun tx ->
      Sent_draft.clear tx t.review.id ~author:(actor t);
      Store.Forge_drafts.delete tx t.review.id ~author:(actor t));
  draft

(* A publish that failed may have worked, if only its answer was lost: then the
   draft can't be discarded, and is there when we look. If we can't look either,
   the record of it stays, for {!settle}. *)
let recover t draft failure =
  match
    ask t @@ fun (module Provider) proc ~dir ->
    Provider.discard_draft proc ~dir t.number draft
  with
  | () ->
      forget t;
      raise failure
  | exception Error.Error _ -> (
      sync_quietly t;
      match recorded t with
      | Some { published_at = Some _; _ } -> finish_published t draft
      | Some { published_at = None; _ } | None -> raise failure)

(* The review it became. *)
let publish_written t ~head request entries { verdict; body } =
  clear_forge_draft t;
  let record f = Context.write t.cx (fun tx -> f tx t.review.id) in
  record (fun tx rid ->
      Store.Forge_drafts.start tx rid ~author:(actor t) verdict ~body
        (sent_entries entries));
  let draft =
    ask t @@ fun (module Provider) proc ~dir ->
    Provider.start_draft proc ~dir t.number ~head request.threads
  in
  record (fun tx rid ->
      Store.Forge_drafts.set_forge_id tx rid ~author:(actor t) draft);
  match
    request.replies
    |> List.iter (fun r ->
        ask t @@ fun (module Provider) proc ~dir ->
        Provider.draft_reply proc ~dir t.number ~draft ~thread:r.to_ r.text);
    ask t @@ fun (module Provider) proc ~dir ->
    Provider.publish_draft proc ~dir t.number draft verdict ~body
  with
  | () -> finish_published t draft
  | exception (Error.Error _ as failure) -> recover t draft failure

(* What was published with it is cleared by now, so text left was written since,
   and stays with it. *)
let clear_change tx rid ~author id =
  match Store.Drafts.find tx rid ~author id with
  | Some { action = `Set_state { body = None; _ }; _ } ->
      ignore (Store.Drafts.delete tx rid ~author id : bool)
  | Some
      {
        action = `Set_state { body = Some _; _ } | `Start_thread _ | `Reply _;
        _;
      }
  | None ->
      ()

let apply_change t { entry; wanted; thread; resolution } =
  match
    ask t @@ fun (module Provider) proc ~dir ->
    Provider.resolve proc ~dir t.number thread resolution
  with
  | () ->
      Context.write t.cx (fun tx ->
          clear_change tx t.review.id ~author:(actor t) entry);
      None
  | exception Error.Error e ->
      Some
        ({
           entry;
           thread = wanted.thread;
           wanted = wanted.state;
           reason = Error.message e;
         }
          : failed_change)

let publish_draft t submit : Published.outcome =
  settle t submit;
  let rid = t.review.id in
  let entries = drafted t in
  Rules.require_submittable rid ~entries:(List.length entries) ~body:submit.body
    submit.verdict;
  let patchsets = Context.read t.cx (fun tx -> Store.Patchsets.all tx rid) in
  let request = request t.cx t.review t.forge patchsets entries in
  let is_written =
    match (request, submit) with
    | ( { threads = []; replies = []; changes = _ },
        { verdict = `Comment; body = None } ) ->
        false
    | _, { verdict = `Comment | `Approve | `Request_changes; body = _ } -> true
  in
  let head = (Patchset.latest patchsets).head in
  let published =
    if is_written then Some (publish_written t ~head request entries submit)
    else None
  in
  let failures = List.filter_map (apply_change t) request.changes in
  (* What was published is there whether or not we can read it back now. *)
  sync_quietly t;
  let batch =
    Option.bind published @@ fun id ->
    Context.read t.cx (fun tx -> Mirror.batch_no tx t.review id)
  in
  { batch; entries = List.length entries; conflicts = []; failures }

(* One at a time: a second would take the first's draft on the forge for one
   left behind. *)
let publish cx review ({ forge; number; _ } : pull_request) verdict ~body =
  let lock = Path.(Git.common_dir (Context.repo cx) / "git-nit-submit.lock") in
  Fs.with_lock lock (fun () ->
      publish_draft { cx; review; forge; number } { verdict; body })
  |> Error.or_fail Submit_under_way

(* One that failed may have been published, if only its answer was lost, so what
   the forge has is read either way. *)
let comment cx review ({ forge; number; _ } : pull_request) ~body =
  let t = { cx; review; forge; number } in
  match
    ask t @@ fun (module Provider) proc ~dir ->
    Provider.post_comment proc ~dir number body
  with
  | id ->
      sync_quietly t;
      Context.read cx (fun tx -> Mirror.review_comment tx review id)
  | exception (Error.Error _ as failure) ->
      sync_quietly t;
      raise failure
