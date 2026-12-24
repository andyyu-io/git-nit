open Model
open Storage
open Types

(* Turns a review's event rows into what callers see, from one snapshot. *)
let events_of cx (s : Snapshot.t) =
  Views.event s.review s.patchsets
    (Snapshot.thread_views cx s)
    (Snapshot.batch_views s)

let event_viewer cx rid = events_of cx (Snapshot.read cx rid)

let since cx after ~limit =
  if limit < 1 then
    Format.kasprintf invalid_arg "Events.since: limit %d is below 1" limit;
  let rows = Context.read cx (fun tx -> Store.Events.since tx after ~limit) in
  let reviews =
    rows
    |> List.fold_left
         (fun acc (r : Store.Events.row) ->
           if List.exists (fun (rid, _) -> Review_id.equal rid r.review) acc
           then acc
           else (r.review, event_viewer cx r.review) :: acc)
         []
  in
  let logged (r : Store.Events.row) : logged_event =
    let _, view =
      reviews |> List.find (fun (rid, _) -> Review_id.equal rid r.review)
    in
    { seq = r.seq; event = view r }
  in
  let as_of = match List.rev rows with last :: _ -> last.seq | [] -> after in
  ({ events = List.map logged rows; as_of } : event_page)

let latest cx : event_page =
  { events = []; as_of = Context.read cx Store.Events.latest }

(* The cursor moves past an event only once [emit] has returned for all that it
   did, so one that wasn't printed whole is read again. It moves past those the
   filter leaves out too. The number emitted. *)
let deliver cx rid filter emit =
  Stored_review.refresh cx rid;
  let viewer = Context.actor_name cx in
  let rows, s =
    Context.read cx @@ fun tx ->
    let from = Store.Cursors.get tx rid viewer in
    (Store.Events.after tx rid ~viewer from, Snapshot.read_in tx rid)
  in
  let event = events_of cx s in
  rows
  |> List.fold_left
       (fun emitted (r : Store.Events.row) ->
         let events =
           event r |> Views.watch_events
           |> List.filter (Event_filter.passes filter)
         in
         List.iter emit events;
         Context.write cx (fun tx -> Store.Cursors.advance tx rid viewer r.seq);
         emitted + List.length events)
       0

let pending cx rid =
  let events = ref [] in
  ignore
    (deliver cx rid Event_filter.everything @@ fun e -> events := e :: !events);
  List.rev !events

type mode = Follow | Once

let poll_seconds = 0.02
let polls_per_git_check = 50

let watch ?(filter = Event_filter.everything) cx rid mode emit =
  let finished delivered =
    match mode with
    | Once when delivered > 0 -> true
    | Once | Follow -> (
        match (Stored_review.find cx rid).state with
        | `Closed _ -> true
        | `Open | `Approved -> false)
  in
  let rec go seen tick =
    let moved =
      tick mod polls_per_git_check = 0
      && Stored_review.sync cx (Stored_review.find cx rid)
    in
    let version = Context.read cx Store.data_version in
    if seen = Some version && not moved then begin
      Eio.Time.sleep (Context.clock cx) poll_seconds;
      go seen (tick + 1)
    end
    else begin
      let delivered = deliver cx rid filter emit in
      Log.debug (fun m ->
          m "read new events"
            ~tags:(Logs.Tag.add Log.events delivered (Context.done_to rid cx)));
      if not (finished delivered) then go (Some version) (tick + 1)
    end
  in
  Log.info (fun m -> m "watching the review" ~tags:(Context.done_to rid cx));
  go None 0
