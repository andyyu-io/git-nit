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

(* The cursor moves past an event only once [emit] has returned for all that it
   did, so one that wasn't printed whole is read again. It moves past those the
   filter leaves out too. The number emitted. *)
let deliver session rid filter emit =
  ignore (Stored_review.synced session rid);
  let viewer = (Context.actor session).name in
  let rows, s =
    Store.read (Context.store session) (fun tx ->
        let from = Store.Cursors.get tx rid viewer in
        (Store.Events.after tx rid ~viewer from, Snapshot.read_in tx rid))
  in
  let event = events_of session s in
  List.fold_left
    (fun emitted (r : Store.Events.row) ->
      let events =
        List.filter (Event_filter.passes filter) (Views.watch_events (event r))
      in
      List.iter emit events;
      Store.write (Context.store session) (fun tx ->
          Store.Cursors.advance tx rid viewer r.seq);
      emitted + List.length events)
    0 rows

let pending session rid =
  let events = ref [] in
  ignore
    (deliver session rid Event_filter.everything (fun e ->
         events := e :: !events));
  List.rev !events

type mode = Follow | Once

let poll_seconds = 0.02
let polls_per_git_check = 50

let watch ?(filter = Event_filter.everything) session rid mode emit =
  let finished delivered =
    match mode with
    | Once when delivered > 0 -> true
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
      let delivered = deliver session rid filter emit in
      Log.debug (fun m ->
          m "read new events"
            ~tags:
              (Logs.Tag.add Log.events delivered (Context.done_to rid session)));
      if not (finished delivered) then go (Some version) (tick + 1)
    end
  in
  Log.info (fun m ->
      m "watching the review" ~tags:(Context.done_to rid session));
  go None 0
