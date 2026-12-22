open Model
open Storage
open Types

(* Turns a review's event rows into what callers see, from one snapshot. *)
let events_of session (s : Snapshot.t) =
  Views.event s.review s.patchsets
    (Snapshot.thread_views session s)
    (Snapshot.batch_views s)

let event_viewer session rid = events_of session (Snapshot.read session rid)

let since session after ~limit =
  if limit < 1 then
    Format.kasprintf invalid_arg "Events.since: limit %d is below 1" limit;
  let rows =
    Store.read (Context.store session) (fun tx ->
        Store.Events.since tx after ~limit)
  in
  let reviews =
    List.fold_left
      (fun acc (r : Store.Events.row) ->
        if List.exists (fun (rid, _) -> Review_id.equal rid r.review) acc then
          acc
        else (r.review, event_viewer session r.review) :: acc)
      [] rows
  in
  let logged (r : Store.Events.row) : logged_event =
    let _, view =
      List.find (fun (rid, _) -> Review_id.equal rid r.review) reviews
    in
    { seq = r.seq; event = view r }
  in
  let as_of = match List.rev rows with last :: _ -> last.seq | [] -> after in
  ({ events = List.map logged rows; as_of } : event_page)

let latest session : event_page =
  {
    events = [];
    as_of = Store.read (Context.store session) Store.Events.latest;
  }

let pending session rid =
  ignore (Stored_review.synced session rid);
  let rows, last, s =
    Store.read (Context.store session) (fun tx ->
        let from = Store.Cursors.get tx rid (Context.actor session).name in
        ( Store.Events.after tx rid ~viewer:(Context.actor session).name from,
          Store.Events.last_seq tx rid,
          Snapshot.read_in tx rid ))
  in
  let events = List.map (events_of session s) rows in
  Store.write (Context.store session) (fun tx ->
      Store.Cursors.set tx rid (Context.actor session).name last);
  events

type mode = Follow | Once

let poll_seconds = 0.02
let polls_per_git_check = 50

let watch session rid mode emit =
  let finished events =
    match mode with
    | Once when events <> [] -> true
    | Once | Follow -> (
        match (Stored_review.find session rid).state with
        | `Closed _ -> true
        | `Open | `Approved -> false)
  in
  let rec go seen tick =
    let moved =
      tick mod polls_per_git_check = 0
      && Stored_review.sync session (Stored_review.find session rid)
    in
    let version = Store.read (Context.store session) Store.data_version in
    if seen = Some version && not moved then begin
      Eio.Time.sleep (Context.clock session) poll_seconds;
      go seen (tick + 1)
    end
    else begin
      let events = pending session rid in
      Log.debug (fun m ->
          m "read new events"
            ~tags:
              (Logs.Tag.add Log.events (List.length events)
                 (Context.done_to rid session)));
      List.iter emit events;
      if not (finished events) then go (Some version) (tick + 1)
    end
  in
  Log.info (fun m ->
      m "watching the review" ~tags:(Context.done_to rid session));
  go None 0
