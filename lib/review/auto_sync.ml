open Model
open Types

type t = {
  session : Session.t;
  viewed : (Review_id.t, float) Hashtbl.t;
  synced : (Review_id.t, float) Hashtbl.t;  (** Or failed to. *)
  warned : (Review_id.t, string) Hashtbl.t;  (** Each one's last warning. *)
}

let create session =
  {
    session;
    viewed = Hashtbl.create 16;
    synced = Hashtbl.create 16;
    warned = Hashtbl.create 16;
  }

let now t = Eio.Time.now (Context.clock t.session)
let view t rid = Hashtbl.replace t.viewed rid (now t)

(* A page polls for events every 1.5 s. *)
let view_seconds = 10.
let viewed_seconds = 15.
let unviewed_seconds = 60.

let is_due ~now ~viewed ~synced =
  let is_viewed =
    match viewed with Some at -> now -. at < view_seconds | None -> false
  in
  match synced with
  | None -> true
  | Some at ->
      now -. at >= if is_viewed then viewed_seconds else unviewed_seconds

(* The same failure is a warning once, until a sync succeeds. *)
let warn t rid message =
  if Hashtbl.find_opt t.warned rid <> Some message then begin
    Hashtbl.replace t.warned rid message;
    Log.warn (fun m ->
        m
          (Format.asprintf "couldn't bring a review up to date: %s" message)
          [ Log.review rid ])
  end

let sync t rid =
  (match Pull_requests.sync t.session rid with
  | () -> Hashtbl.remove t.warned rid
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception Error.Error e -> warn t rid (Error.message e)
  | exception e -> warn t rid (Printexc.to_string e));
  Hashtbl.replace t.synced rid (now t)

(* Such as when the database is busy: there is another try in a second. *)
let live t =
  match Pull_requests.live t.session with
  | live -> live
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      Log.warn (fun m ->
          m
            (Format.asprintf "couldn't list the reviews to bring up to date: %s"
               (Printexc.to_string e))
            []);
      []

let rec run t =
  live t
  |> List.filter (fun rid ->
      is_due ~now:(now t)
        ~viewed:(Hashtbl.find_opt t.viewed rid)
        ~synced:(Hashtbl.find_opt t.synced rid))
  |> List.iter (sync t);
  Eio.Time.sleep (Context.clock t.session) 1.;
  run t
