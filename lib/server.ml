open Types

type t = {
  env : Core.env;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
  hosts : string list;  (** The [Host] values that name this server. *)
  mutable synced_at : float option;
      (** When branches were last checked for new revisions. *)
}

(* How often reading events also checks branches for new revisions. *)
let sync_seconds = 2.0
let default_limit = 100

let port socket =
  match Eio.Net.listening_addr socket with
  | `Tcp (_, port) -> port
  | `Unix path ->
      Format.kasprintf invalid_arg "Server.port: a Unix socket, %s" path

let url socket = Format.asprintf "http://127.0.0.1:%d/" (port socket)

type request =
  | List_reviews
  | Show_review of Review_id.t
  | List_threads of Review_id.t
  | Start_thread of Review_id.t
  | Reply of Review_id.t * Thread_no.t
  | Mark_addressed of Review_id.t * Thread_no.t
  | Resolve of Review_id.t * Thread_no.t
  | Reopen of Review_id.t * Thread_no.t
  | Show_draft of Review_id.t
  | Discard of Review_id.t * Draft_entry_id.t
  | Submit of Review_id.t
  | Close of Review_id.t
  | Events
  | Latest_event

let ( let* ) = Option.bind
let num of_int s = Option.map of_int (int_of_string_opt s)

let route (meth : Http.Method.t) path =
  let review = num Review_id.of_int and thread = num Thread_no.of_int in
  let on_thread r n f =
    let* r = review r in
    let* n = thread n in
    Some (f (r, n))
  in
  let on_review r f = Option.map f (review r) in
  match (meth, path) with
  | `GET, [ "api"; "reviews" ] -> Some List_reviews
  | `GET, [ "api"; "reviews"; r ] -> on_review r (fun r -> Show_review r)
  | `GET, [ "api"; "reviews"; r; "threads" ] ->
      on_review r (fun r -> List_threads r)
  | `POST, [ "api"; "reviews"; r; "threads" ] ->
      on_review r (fun r -> Start_thread r)
  | `POST, [ "api"; "reviews"; r; "threads"; n; "replies" ] ->
      on_thread r n (fun (r, n) -> Reply (r, n))
  | `POST, [ "api"; "reviews"; r; "threads"; n; "addressed" ] ->
      on_thread r n (fun (r, n) -> Mark_addressed (r, n))
  | `POST, [ "api"; "reviews"; r; "threads"; n; "resolve" ] ->
      on_thread r n (fun (r, n) -> Resolve (r, n))
  | `POST, [ "api"; "reviews"; r; "threads"; n; "reopen" ] ->
      on_thread r n (fun (r, n) -> Reopen (r, n))
  | `GET, [ "api"; "reviews"; r; "draft" ] ->
      on_review r (fun r -> Show_draft r)
  | `DELETE, [ "api"; "reviews"; r; "draft"; e ] ->
      let* r = review r in
      let* e = num Draft_entry_id.of_int e in
      Some (Discard (r, e))
  | `POST, [ "api"; "reviews"; r; "submit" ] -> on_review r (fun r -> Submit r)
  | `POST, [ "api"; "reviews"; r; "close" ] -> on_review r (fun r -> Close r)
  | `GET, [ "api"; "events" ] -> Some Events
  | `GET, [ "api"; "events"; "latest" ] -> Some Latest_event
  | _ -> None

let status : Error.t -> Http.Status.t = function
  | Review_not_found _ | Thread_not_found _ | Draft_entry_not_found _
  | No_route _ ->
      `Not_found
  | Author_only _ | Reviewer_only _ | Host_not_allowed _ | Origin_not_allowed _
    ->
      `Forbidden
  | Review_closed _ | Open_review_exists _ | Invalid_thread_transition _
  | Detached_head | Branch_not_found _ | No_merge_base _ ->
      `Conflict
  | Nothing_to_submit _ | Invalid_line_range _ | Lines_out_of_range _
  | Path_not_in_revision _ ->
      `Unprocessable_entity
  | Invalid_body _ | Invalid_query _ -> `Bad_request
  | Git_failed _ | Schema_mismatch _ | No_author -> `Internal_server_error

(* Requests and their answers *)

let parse read text =
  match read text with
  | v -> v
  | exception (Atdgen_runtime.Oj_run.Error reason | Yojson.Json_error reason) ->
      Error.fail (Invalid_body reason)

let query uri name of_string =
  match Uri.get_query_param uri name with
  | None -> None
  | Some value -> (
      match of_string value with
      | Some v -> Some v
      | None -> Error.fail (Invalid_query (name, value)))

let positive s =
  Option.bind (int_of_string_opt s) (fun n -> if n >= 1 then Some n else None)

let position s =
  Option.bind (int_of_string_opt s) (fun n ->
      if n >= 0 then Some (Event_seq.of_int n) else None)

let json write v = write v

let json_list write xs =
  let b = Buffer.create 4096 in
  Atdgen_runtime.Oj_run.write_list write b xs;
  Buffer.contents b

let sync_if_due t =
  let now = Eio.Time.now t.clock in
  match t.synced_at with
  | Some at when now -. at < sync_seconds -> ()
  | Some _ | None ->
      Core.sync_reviews t.env;
      t.synced_at <- Some now

let events t uri =
  sync_if_due t;
  let after =
    Option.value (query uri "after" position) ~default:(Event_seq.of_int 0)
  in
  let limit =
    Option.value (query uri "limit" positive) ~default:default_limit
  in
  json Api_j.string_of_event_page (Core.events_since t.env after ~limit)

let start_thread env rid body =
  let r = parse Api_j.new_thread_request_of_string body in
  Core.comment env rid
    {
      path = r.path;
      side = r.side;
      lines = { first = r.start; last = r.end_ };
      body = r.body;
      suggestion = r.suggestion;
    }

let reply env rid tn body =
  let r = parse Api_j.reply_request_of_string body in
  Core.reply env rid tn ~body:r.body ~suggestion:r.suggestion

let note body = (parse Api_j.note_request_of_string body).body

let submit env rid body =
  let r = parse Api_j.submit_request_of_string body in
  Core.submit env rid r.verdict ~body:r.body

let answer t uri body = function
  | List_reviews ->
      json_list Api_j.write_review_summary
        (Core.list t.env (query uri "state" Review_state.of_string))
  | Show_review rid -> json Api_j.string_of_review_detail (Core.show t.env rid)
  | List_threads rid ->
      json_list Api_j.write_thread
        (Core.threads t.env rid (query uri "state" Thread_state.of_string))
  | Start_thread rid ->
      json Api_j.string_of_draft_entry (start_thread t.env rid body)
  | Reply (rid, tn) ->
      json Api_j.string_of_draft_entry (reply t.env rid tn body)
  | Mark_addressed (rid, tn) ->
      json Api_j.string_of_draft_entry
        (Core.addressed t.env rid tn ~body:(note body))
  | Resolve (rid, tn) ->
      json Api_j.string_of_draft_entry (Core.resolve t.env rid tn)
  | Reopen (rid, tn) ->
      json Api_j.string_of_draft_entry
        (Core.reopen t.env rid tn ~body:(note body))
  | Show_draft rid -> json Api_j.string_of_draft (Core.draft t.env rid)
  | Discard (rid, e) -> json Api_j.string_of_draft (Core.discard t.env rid e)
  | Submit rid -> json Api_j.string_of_submitted (submit t.env rid body)
  | Close rid -> json Api_j.string_of_review (Core.close t.env rid)
  | Events -> events t uri
  | Latest_event -> json Api_j.string_of_event_page (Core.latest_event t.env)

(* Who may call *)

let require_host t headers =
  let host = Http.Header.get headers "host" in
  match host with
  | Some h when List.mem h t.hosts -> ()
  | Some _ | None -> Error.fail (Host_not_allowed host)

let require_origin t headers =
  match Http.Header.get headers "origin" with
  | None -> ()
  | Some origin
    when List.exists
           (fun host -> String.equal origin (Format.asprintf "http://%s" host))
           t.hosts ->
      ()
  | Some origin -> Error.fail (Origin_not_allowed origin)

let handle t (request : Http.Request.t) body =
  let headers = Http.Request.headers request in
  let uri = Uri.of_string (Http.Request.resource request) in
  let meth = Http.Request.meth request in
  let path =
    List.filter (fun s -> s <> "") (String.split_on_char '/' (Uri.path uri))
  in
  match
    require_host t headers;
    require_origin t headers;
    match route meth path with
    | Some r -> answer t uri body r
    | None -> Error.fail (No_route (Http.Method.to_string meth, Uri.path uri))
  with
  | text -> (`OK, text)
  | exception Error.Error e -> (status e, Yojson.Safe.to_string (Error.json e))

(* A request that declares no length has no body (RFC 9112, 6.3); cohttp
   would read one until the connection closes. *)
let read_body request body =
  match Http.Request.has_body request with
  | `Yes -> Eio.Buf_read.(parse_exn take_all) body ~max_size:(64 * 1024 * 1024)
  | `No | `Unknown -> ""

let run env ~clock ?stop socket =
  let p = port socket in
  let t =
    {
      env;
      clock :> float Eio.Time.clock_ty Eio.Resource.t;
      hosts =
        [ Format.asprintf "127.0.0.1:%d" p; Format.asprintf "localhost:%d" p ];
      synced_at = None;
    }
  in
  let callback _conn request body =
    let status, text = handle t request (read_body request body) in
    let headers =
      Http.Header.of_list
        [ ("content-type", "application/json"); ("cache-control", "no-store") ]
    in
    Cohttp_eio.Server.respond_string ~headers ~status ~body:text ()
  in
  let on_error exn = Logs.err (fun m -> m "request failed: %a" Fmt.exn exn) in
  match stop with
  | Some stop ->
      Cohttp_eio.Server.run ~stop ~on_error socket
        (Cohttp_eio.Server.make ~callback ())
  | None ->
      Cohttp_eio.Server.run ~on_error socket
        (Cohttp_eio.Server.make ~callback ())
