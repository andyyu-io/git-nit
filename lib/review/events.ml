open Model
open Storage
open Types

(* Turns a review's event rows into what callers see, from one read of it. *)
let events_of cx (s : Published.t) =
  Views.event s.review s.patchsets
    (Published.thread_views cx s)
    (Published.batch_views s) s.review_comments

let event_viewer cx rid = events_of cx (Published.read cx rid)

let since cx after ~limit =
  if limit < 1 then
    Format.kasprintf invalid_arg "Events.since: limit %d is below 1" limit;
  let rows = Context.read cx (fun tx -> Store.Events.since tx after ~limit) in
  let viewer = Fun.memo (module Review_id) (event_viewer cx) in
  let logged (r : Store.Events.row) : logged_event =
    { seq = r.seq; event = viewer r.review r }
  in
  let as_of =
    match List.last_opt rows with Some last -> last.seq | None -> after
  in
  ({ events = List.map logged rows; as_of } : event_page)

let latest cx : event_page =
  { events = []; as_of = Context.read cx Store.Events.latest }

(* The cursor moves past an event only once [emit] has returned for all that it
   did, so one that wasn't printed whole is read again. It moves past those the
   filter leaves out too. The number emitted. *)
let deliver cx rid filter emit =
  ignore (Stored_review.refresh cx rid : Store.Reviews.row);
  let viewer = Context.actor_name cx in
  let rows, s =
    Context.read cx @@ fun tx ->
    let from = Store.Cursors.get tx rid viewer in
    (Store.Events.after tx rid ~viewer from, Published.read_in tx rid)
  in
  let event = events_of cx s in
  rows
  |> List.fold ~init:0 @@ fun emitted (r : Store.Events.row) ->
     let events =
       event r |> Views.watch_events |> List.filter (Event_filter.passes filter)
     in
     List.iter emit events;
     Context.write cx (fun tx -> Store.Cursors.advance tx rid viewer r.seq);
     emitted + List.length events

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
      && Stored_review.record_if_moved cx (Stored_review.find cx rid)
    in
    let version = Context.read cx Store.data_version in
    if seen = Some version && not moved then begin
      Eio.Time.sleep (Context.clock cx) poll_seconds;
      go seen (tick + 1)
    end
    else begin
      let delivered = deliver cx rid filter emit in
      Log.debug (fun m ->
          m "read new events" (Context.done_to rid cx [ Log.events delivered ]));
      if not (finished delivered) then go (Some version) (tick + 1)
    end
  in
  Log.info (fun m -> m "watching the review" (Context.done_to rid cx []));
  go None 0
