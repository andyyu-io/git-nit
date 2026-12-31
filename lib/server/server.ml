open Model
open Review
open Types
module Listener = Listener

type t = {
  session : Session.t;
  auto_index : Auto_index.t;
  auto_sync : Auto_sync.t;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
  hosts : string list;  (** The [Host] values that name this server. *)
  keymap : keymap;  (** Read from git config when the server started. *)
  themes : themes;  (** Read from git config when the server started. *)
  mutable synced_at : float option;
      (** When branches were last checked for new patchsets. *)
  mutable requests : int;  (** How many have come in, which numbers them. *)
}

(* How often reading events also checks branches for new patchsets. *)
let sync_seconds = 2.0
let default_limit = 100

(* How many items a page of a list has, unless the query says. *)
let default_page = 30

let request_field =
  Logging.int "request" ~doc:"The request being answered, by number."

let method_field = Logging.string "method" ~doc:"A request's method."
let target_field = Logging.string "target" ~doc:"A request's path and query."
let status_field = Logging.int "status" ~doc:"The response's status."
let refusal_field = Logging.string "refusal" ~doc:"The code of our error."

let backtrace_field =
  Logging.string "backtrace" ~doc:"Where the exception was raised."

let ( let* ) = Option.bind
let num of_int s = int_of_string_opt s |> Option.map of_int

(* The path that the last segments of a URL spell. *)
let path_of segments = String.concat "/" segments |> Path.of_string

let status : Error.t -> Http.Status.t = function
  | Review_not_found _ | Thread_not_found _ | Draft_entry_not_found _
  | No_route _ ->
      `Not_found
  | Author_only _ | Reviewer_only _ | Pull_request_person_only _
  | Host_not_allowed _ | Origin_not_allowed _ ->
      `Forbidden
  | Commit_not_found _ | Commit_not_indexed _ | No_index_log _
  | File_not_found _ | Blob_not_found _ | Branch_not_found _ ->
      `Not_found
  | Review_closed _ | Invalid_thread_transition _ | Detached_head
  | No_merge_base _ | Author_kind_mismatch _ | Open_review_exists _
  | Nothing_to_submit _ | Forge_draft_exists _ | Published_already _
  | Submit_under_way | Drafted_lines_gone _ | Pull_request_branch_has_commits _
  | Pull_request_worktree_has_changes _ ->
      `Conflict
  | Invalid_line_range _ | Lines_out_of_range _ | Path_not_in_patchset _
  | Lines_not_in_diff _ | Pull_request_comment_needs_review _
  | Review_state_not_settable _ ->
      `Unprocessable_entity
  | Invalid_body _ | Invalid_query _ | Missing_query _ -> `Bad_request
  | Git_failed _ | Forge_command_failed _ | Forge_command_missing _
  | Forge_timed_out _ | No_remote_for_pull_request _ | Schema_mismatch _
  | No_author | Agent_needs_name | Unknown_key_action _ | Invalid_key _
  | Key_bound_twice _ | Unknown_theme_setting _ | Unknown_theme _
  | Unknown_theme_variable _ | Unknown_theme_base _ | Invalid_colour _
  | Builtin_theme_redefined _ | Invalid_port _ | Port_in_use _
  | Language_server_failed _ | No_files_to_index _ | No_index_command
  | Index_command_file_exists _ | No_projects_found _
  | Index_command_in_git_config _ | Invalid_index_approval _
  | Index_command_not_allowed _ | Uncommitted_changes | Changed_while_indexing
  | Event_filter_failed _ | Index_command_failed _ | No_scip_files _
  | Invalid_scip_file _ | Name_outside_file _ ->
      `Internal_server_error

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

let number of_int s = Option.bind (int_of_string_opt s) of_int
let positive = number (fun n -> if n >= 1 then Some n else None)
let from_zero = number (fun n -> if n >= 0 then Some n else None)
let position s = from_zero s |> Option.map Event_seq.of_int

let sync_if_due t =
  let now = Eio.Time.now t.clock in
  match t.synced_at with
  | Some at when now -. at < sync_seconds -> ()
  | Some _ | None ->
      Reviews.sync t.session;
      t.synced_at <- Some now

let events t uri =
  sync_if_due t;
  query uri "viewing" (num Review_id.of_int)
  |> Option.iter (Auto_sync.view t.auto_sync);
  let after =
    query uri "after" position |> Option.value ~default:(Event_seq.of_int 0)
  in
  let limit =
    query uri "limit" positive |> Option.value ~default:default_limit
  in
  Events.since t.session after ~limit

let page_limit uri =
  query uri "limit" positive |> Option.value ~default:default_page

let direction uri = query uri "direction" Direction.of_string

let review_order uri : Review_order.t =
  let default = Review_order.default in
  {
    sort =
      query uri "sort" Review_sort.of_string
      |> Option.value ~default:default.sort;
    direction = direction uri |> Option.value ~default:default.direction;
  }

(* A cursor from a list with another sort isn't a place in this one. *)
let review_cursor sort s =
  match Review_cursor.of_string s with
  | Some cursor when cursor.sort = sort -> Some cursor
  | Some _ | None -> None

let list_reviews session uri =
  let order = review_order uri in
  Reviews.list session
    ?state:(query uri "state" Review_state_kind.of_string)
    ~order
    ?after:(query uri "after" (review_cursor order.sort))
    ~limit:(page_limit uri) ()

let list_branches session uri =
  Branches.list session ?direction:(direction uri)
    ?after:(query uri "after" Branch_cursor.of_string)
    ~limit:(page_limit uri) ()

let required uri name of_string =
  query uri name of_string |> Error.or_fail (Missing_query name)

let range uri = (required uri "from" Oid.of_hex, required uri "to" Oid.of_hex)

let start_thread session rid (r : new_thread_request) =
  Drafts.comment session rid
    {
      path = r.path;
      side = r.side;
      lines = { first = r.line_start; last = r.line_end };
      body = r.body;
      suggestion = r.suggestion;
    }

let add_entry session rid body =
  match parse Api_j.draft_request_of_string body with
  | `Start_thread r -> start_thread session rid r
  | `Reply r ->
      Drafts.reply session rid r.thread ~body:r.body ~suggestion:r.suggestion
  | `Set_state c -> Drafts.set_state session rid c.thread c.state ~body:c.body

let edit_entry session rid entry body =
  let patch = parse Api_j.draft_entry_patch_of_string body in
  Drafts.edit session rid entry ~body:patch.body

let create_review session body =
  let r = parse Api_j.review_request_of_string body in
  let session =
    match r.author with
    | Some a -> Session.acting_as session a
    | None -> session
  in
  Reviews.request session ~head:r.branch ?base:r.base ~title:r.title
    ~body:r.body ()

let patch_review session rid body =
  match parse Api_j.review_patch_of_string body with
  | { state = Some ((`Open | `Approved) as state); body = _ } ->
      Error.fail (Review_state_not_settable state)
  | { state = Some `Closed; body } ->
      body
      |> Option.iter (fun body ->
          ignore (Reviews.edit session ~body rid : review));
      Reviews.close session rid
  | { state = None; body = Some body } -> Reviews.edit session ~body rid
  | { state = None; body = None } ->
      Error.fail (Invalid_body "it has neither `state` nor `body`")

let mark_viewed session rid path body =
  let blobs = parse Api_j.file_blobs_of_string body in
  Reviews.mark_viewed session rid { path; blobs }

let create_batch session rid body =
  let r = parse Api_j.batch_request_of_string body in
  Drafts.submit session rid r.verdict ~body:r.body

let create_review_comment session rid body =
  let r = parse Api_j.review_comment_request_of_string body in
  Reviews.comment session rid ~body:r.body

let path_in uri = required uri "path" (fun path -> Some (Path.of_string path))

let position_in uri : code_position =
  {
    line = required uri "line" (number Line.of_one_based);
    character = required uri "character" (number Col.of_one_based);
  }

(* Routes, each beside its answer: [None] for a method and path the API lacks. *)

let string_of_list write xs =
  let buffer = Buffer.create 4096 in
  Atdgen_runtime.Oj_run.write_list write buffer xs;
  Buffer.contents buffer

let json write x = Some (Response.json `OK (write x))
let json_list write = json (string_of_list write)

(* An answer named by object ids, which never changes. *)
let lasting media body : Response.t option =
  Some { status = `OK; media; caching = Immutable; body = Whole body }

let streamed media send : Response.t option =
  Some { status = `OK; media; caching = No_store; body = Streamed send }

let review_api { session; _ } rid (meth : Http.Method.t) path uri body =
  match (meth, path) with
  | `GET, [] -> Reviews.show session rid |> json Api_j.string_of_review_detail
  | `PATCH, [] -> patch_review session rid body |> json Api_j.string_of_review
  | `GET, [ "threads" ] ->
      query uri "state" Thread_state.of_string
      |> Reviews.threads session rid
      |> json_list Api_j.write_thread
  | `GET, [ "threads"; n ] ->
      let* tn = num Thread_no.of_int n in
      Reviews.thread session rid tn |> json Api_j.string_of_thread
  | `GET, [ "draft" ] -> Drafts.show session rid |> json Api_j.string_of_draft
  | `POST, [ "draft"; "entries" ] ->
      add_entry session rid body |> json Api_j.string_of_draft_entry
  | `PATCH, [ "draft"; "entries"; e ] ->
      let* entry = num Draft_entry_id.of_int e in
      edit_entry session rid entry body |> json Api_j.string_of_draft_entry
  | `DELETE, [ "draft"; "entries"; e ] ->
      let* entry = num Draft_entry_id.of_int e in
      Drafts.discard session rid entry |> json Api_j.string_of_draft
  | `POST, [ "batches" ] ->
      create_batch session rid body |> json Api_j.string_of_submitted
  | `POST, [ "comments" ] ->
      create_review_comment session rid body
      |> json Api_j.string_of_review_comment
  | `GET, [ "viewed" ] ->
      Reviews.viewed session rid |> json Api_j.string_of_viewed_files
  | `PUT, "viewed" :: (_ :: _ as segments) ->
      mark_viewed session rid (path_of segments) body
      |> json Api_j.string_of_viewed_files
  | `DELETE, "viewed" :: (_ :: _ as segments) ->
      Reviews.unmark_viewed session rid (path_of segments)
      |> json Api_j.string_of_viewed_files
  | _ -> None

let commit_api { session; auto_index; _ } commit (meth : Http.Method.t) path uri
    =
  match (meth, path) with
  | `GET, [] ->
      Repository.commit session commit |> Api_j.string_of_commit |> lasting Json
  | `GET, "files" :: (_ :: _ as segments) ->
      Repository.file session commit (path_of segments)
      |> Api_j.string_of_file_version |> lasting Json
  | `GET, "names" :: (_ :: _ as segments) ->
      Indexes.names session commit ~path:(path_of segments)
      |> json Api_j.string_of_file_names
  | `GET, [ "index" ] ->
      Auto_index.state auto_index commit |> json Api_j.string_of_index_state
  | `POST, [ "index" ] ->
      Auto_index.view auto_index commit |> json Api_j.string_of_index_state
  | `POST, [ "index"; "retry" ] ->
      Auto_index.retry auto_index commit |> json Api_j.string_of_index_state
  | `GET, [ "index"; "log" ] ->
      Auto_index.log auto_index commit |> streamed Text
  | `GET, [ "hover" ] ->
      Indexes.hover session commit ~encoding:Utf16 ~path:(path_in uri)
        (position_in uri)
      |> json_list Api_j.write_symbol_docs
  | `GET, [ q ] ->
      let* query = Symbol_query.of_string q in
      Indexes.locate session commit query ~encoding:Utf16 ~path:(path_in uri)
        (position_in uri)
      |> json_list Api_j.write_location
  | _ -> None

let api ({ session; _ } as t) (meth : Http.Method.t) path uri body =
  match (meth, path) with
  | `GET, [ "me" ] -> Session.actor session |> json Api_j.string_of_author
  | `GET, [ "repository" ] ->
      Repository.describe session |> json Api_j.string_of_repository
  | `GET, [ "authors" ] ->
      Session.authors session |> json_list Api_j.write_author
  | `POST, [ "reviews" ] ->
      create_review session body |> json Api_j.string_of_review
  | `GET, [ "reviews" ] ->
      list_reviews session uri |> json Api_j.string_of_review_page
  | `GET, [ "reviews"; "counts" ] ->
      Reviews.counts session |> json Api_j.string_of_review_counts
  | _, "reviews" :: r :: path ->
      let* rid = num Review_id.of_int r in
      review_api t rid meth path uri body
  | `GET, [ "events" ] -> events t uri |> json Api_j.string_of_event_page
  | `GET, [ "events"; "latest" ] ->
      Events.latest session |> json Api_j.string_of_event_page
  | `GET, [ "commits" ] ->
      let from, to_ = range uri in
      Repository.commits session ~from ~to_
      |> string_of_list Api_j.write_commit
      |> lasting Json
  | _, "commits" :: c :: path ->
      let* commit = Oid.of_hex c in
      commit_api t commit meth path uri
  | `GET, [ "branches" ] ->
      list_branches session uri |> json Api_j.string_of_branch_page
  | `GET, "branches" :: (_ :: _ as name) ->
      Branches.show session (String.concat "/" name)
      |> json Api_j.string_of_branch_detail
  | `GET, [ "diff" ] ->
      let from, to_ = range uri in
      Repository.diff session ~from ~to_ |> Api_j.string_of_diff |> lasting Json
  | `GET, [ "diff"; "order" ] ->
      let from, to_ = range uri in
      Indexes.reading_order session ~from ~to_ |> json_list Api_j.write_path
  | `GET, [ "blobs"; b ] ->
      let* blob = Blob_id.of_hex b in
      Repository.blob session blob |> lasting Binary
  | `GET, [ "keymap" ] -> t.keymap |> json Api_j.string_of_keymap
  | `GET, [ "themes" ] -> t.themes |> json Api_j.string_of_themes
  | _ -> None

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
    when t.hosts
         |> List.exists (fun host ->
             String.equal origin (Format.asprintf "http://%s" host)) ->
      ()
  | Some origin -> Error.fail (Origin_not_allowed origin)

let about request fields =
  method_field (Http.Method.to_string (Http.Request.meth request))
  :: target_field (Http.Request.resource request)
  :: fields

let log_refused request e =
  Log.info @@ fun m ->
  m "refused a request" (about request [ refusal_field (Error.kind e) ])

(* A request that takes this long is logged at info, not debug. *)
let slow = Mtime.Span.(1 * s)

let log_answered request (response : Response.t) elapsed =
  let level : Logs.level =
    if Mtime.Span.is_longer elapsed ~than:slow then Info else Debug
  in
  Log.msg level @@ fun m ->
  m "answered a request"
    (about request
       [
         status_field (Http.Status.to_int response.status);
         Logging.duration elapsed;
       ])

(* Ends the connection of a request whose failure is already logged. *)
exception Failed_to_answer

let log_failed request e backtrace =
  Log.err @@ fun m ->
  m "failed to answer a request"
    (about request
       [
         Logging.error e;
         backtrace_field (Printexc.raw_backtrace_to_string backtrace);
       ])

let log_broken_connection = function
  | Failed_to_answer -> ()
  | e -> Log.warn @@ fun m -> m "a connection failed" [ Logging.error e ]

let handle t (request : Http.Request.t) body =
  let headers = Http.Request.headers request in
  let uri = Uri.of_string (Http.Request.resource request) in
  let meth = Http.Request.meth request in
  let path =
    Uri.path uri |> String.split_on_char '/'
    |> List.filter_map @@ fun s ->
       if s = "" then None else Some (Uri.pct_decode s)
  in
  let no_route = Error.No_route (Http.Method.to_string meth, Uri.path uri) in
  match
    require_host t headers;
    require_origin t headers;
    match (meth, path) with
    | _, "api" :: path -> api t meth path uri body |> Error.or_fail no_route
    | `GET, _ -> Static.asset path
    | _, _ -> Error.fail no_route
  with
  | response -> response
  | exception Error.Error e ->
      log_refused request e;
      Error.json e |> Yojson.Safe.to_string |> Response.json (status e)

(* A request that declares no length has no body (RFC 9112, 6.3); cohttp
   would read one until the connection closes. *)
let read_body request body =
  match Http.Request.has_body request with
  | `Yes -> Eio.Buf_read.(parse_exn take_all) body ~max_size:(64 * 1024 * 1024)
  | `No | `Unknown -> ""

(* Answers a request, logging how it went. *)
let answer_logged t request body =
  t.requests <- t.requests + 1;
  Logging.with_fields [ request_field t.requests ] @@ fun () ->
  let elapsed = Logging.stopwatch () in
  match handle t request body with
  | response ->
      log_answered request response (elapsed ());
      response
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      log_failed request e (Printexc.get_raw_backtrace ());
      raise Failed_to_answer

let respond (r : Response.t) =
  let headers =
    Http.Header.of_list
      [
        ("content-type", Response.media_type r.media);
        ("cache-control", Response.cache_control r.caching);
      ]
  in
  match r.body with
  | Whole body ->
      Cohttp_eio.Server.respond_string ~headers ~status:r.status ~body ()
  | Streamed read ->
      fun writer ->
        read @@ fun body ->
        Cohttp_eio.Server.respond ~headers ~status:r.status ~body () writer

let run session ~clock ~auto_index ~auto_sync ~keymap ~themes ?stop socket =
  let p = Listener.port socket in
  let t =
    {
      session;
      auto_index;
      auto_sync;
      clock :> float Eio.Time.clock_ty Eio.Resource.t;
      hosts =
        [ Format.asprintf "127.0.0.1:%d" p; Format.asprintf "localhost:%d" p ];
      synced_at = None;
      requests = 0;
      keymap;
      themes;
    }
  in
  let callback _conn request body =
    read_body request body |> answer_logged t request |> respond
  in
  let on_error = log_broken_connection in
  match stop with
  | Some stop ->
      Cohttp_eio.Server.run ~stop ~on_error socket
        (Cohttp_eio.Server.make ~callback ())
  | None ->
      Cohttp_eio.Server.run ~on_error socket
        (Cohttp_eio.Server.make ~callback ())
