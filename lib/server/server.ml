open Model
open Review
open Types
module Log = (val Logging.source "git-nit.server" ~doc:"The web API and UI")

type t = {
  env : Core.env;
  auto_index : Auto_index.t;
  clock : float Eio.Time.clock_ty Eio.Resource.t;
  hosts : string list;  (** The [Host] values that name this server. *)
  keymap : keymap;  (** Read from git config when the server started. *)
  themes : themes;  (** Read from git config when the server started. *)
  mutable synced_at : float option;
      (** When branches were last checked for new revisions. *)
  mutable requests : int;  (** How many have come in, which numbers them. *)
}

(* How often reading events also checks branches for new revisions. *)
let sync_seconds = 2.0
let default_limit = 100

let port socket =
  match Eio.Net.listening_addr socket with
  | `Tcp (_, port) -> port
  | `Unix path ->
      Format.kasprintf invalid_arg "Server.port: a Unix socket, %s" path

let url_at port = Format.asprintf "http://127.0.0.1:%a/" Port.pp port
let url socket = url_at (port socket)

let port_field =
  Logging.field "port" ~doc:"The port a log is about." (fun (p : Port.t) ->
      `Int p)

let request_field =
  Logging.int "request" ~doc:"The request being answered, by number."

let method_field = Logging.string "method" ~doc:"A request's method."
let target_field = Logging.string "target" ~doc:"A request's path and query."
let status_field = Logging.int "status" ~doc:"The response's status."
let refusal_field = Logging.string "refusal" ~doc:"The code of our error."

let backtrace_field =
  Logging.string "backtrace" ~doc:"Where the exception was raised."

(* How long a second [serve] waits for whatever holds its port to answer. *)
let probe_seconds = 2.0

(* The repository a git-nit server on [port] serves, if what listens there
   answers [/api/repository] in time. *)
let served_at net clock port =
  let uri = Uri.of_string (Format.asprintf "%sapi/repository" (url_at port)) in
  let ask () =
    Eio.Switch.run (fun sw ->
        let client = Cohttp_eio.Client.make ~https:None net in
        let response, body = Cohttp_eio.Client.get client ~sw uri in
        match Http.Response.status response with
        | `OK ->
            Some
              (Api_j.repository_of_string
                 (Eio.Buf_read.(parse_exn take_all) body ~max_size:(64 * 1024)))
        | _ -> None)
  in
  match Eio.Time.with_timeout clock probe_seconds (fun () -> Ok (ask ())) with
  | Ok answer -> answer
  | Error `Timeout -> None
  | exception
      (( Eio.Io _ | Failure _ | End_of_file | Eio.Buf_read.Buffer_limit_exceeded
       | Yojson.Json_error _ | Atdgen_runtime.Oj_run.Error _ ) as e) ->
      Log.info (fun m ->
          m "what holds the port isn't git nit serve"
            ~tags:Logs.Tag.(empty |> add port_field port |> add Logging.error e));
      None

type 'tag bound =
  | Listening of 'tag Eio.Net.listening_socket_ty Eio.Resource.t
  | Served_already of string

(* What to do when [port] is taken: show the server there if it serves this
   repository. *)
let taken net clock env port =
  match served_at net clock port with
  | Some (served : repository)
    when String.equal served.common_dir (Core.repository env).common_dir ->
      Served_already (url_at port)
  | Some _ | None -> Error.fail (Port_in_use port)

let bind ~sw net port =
  Eio.Net.listen ~sw ~backlog:128 ~reuse_addr:true net
    (`Tcp (Eio.Net.Ipaddr.V4.loopback, port))

let listen_free ~sw net = bind ~sw net 0

let listen ~sw net ~clock env port =
  match bind ~sw net port with
  | socket -> Listening socket
  | exception Eio.Io (Eio.Exn.X (Eio_unix.Unix_error (EADDRINUSE, _, _)), _) ->
      taken net clock env port

(* The web UI's files *)

(* What kind of file a response holds. *)
type media = Json | Html | Javascript | Css | Svg | Wasm | Binary

let media_type = function
  | Json -> "application/json"
  | Html -> "text/html; charset=utf-8"
  | Javascript -> "text/javascript; charset=utf-8"
  | Css -> "text/css; charset=utf-8"
  | Svg -> "image/svg+xml"
  | Wasm -> "application/wasm"
  | Binary -> "application/octet-stream"

let media_of_path path =
  match Filename.extension path with
  | ".html" -> Html
  | ".js" -> Javascript
  | ".css" -> Css
  | ".svg" -> Svg
  | ".wasm" -> Wasm
  | ".json" -> Json
  | _ -> Binary

(* How long a browser may keep a response. *)
type caching =
  | No_store
  | Immutable
      (** Vite names the files under [assets/] by their hash, so a name never
          means other content. *)

let cache_control = function
  | No_store -> "no-store"
  | Immutable -> "public, max-age=31536000, immutable"

type response = {
  status : Http.Status.t;
  media : media;
  caching : caching;
  body : string;
}

let json status body = { status; media = Json; caching = No_store; body }

let index () =
  match Assets.read "index.html" with
  | Some body -> { status = `OK; media = Html; caching = No_store; body }
  | None -> failwith "Server.index: the web UI has no index.html"

(* A path that names no file is one of the app's own pages, which index.html
   draws. *)
let asset path =
  let name = String.concat "/" path in
  match (Assets.read name, path) with
  | Some body, "assets" :: _ ->
      { status = `OK; media = media_of_path name; caching = Immutable; body }
  | Some body, _ ->
      { status = `OK; media = media_of_path name; caching = No_store; body }
  | None, _ -> index ()

(* A route, typed by what it answers with. *)
type _ request =
  | Me : author request
  | Repository : repository request
  | List_authors : author list request
  | Create_review : review request
  | List_reviews : review_summary list request
  | Show_review : Review_id.t -> review_detail request
  | Patch_review : Review_id.t -> review request
  | List_threads : Review_id.t -> thread list request
  | Show_thread : Review_id.t * Thread_no.t -> thread request
  | Show_draft : Review_id.t -> draft request
  | Add_entry : Review_id.t -> draft_entry request
  | Edit_entry : Review_id.t * Draft_entry_id.t -> draft_entry request
  | Discard : Review_id.t * Draft_entry_id.t -> draft request
  | Create_batch : Review_id.t -> submitted request
  | Events : event_page request
  | Latest_event : event_page request
  | Commits : commit list request
  | Show_commit : Oid.t -> commit request
  | Show_file : Oid.t * string -> file_version request
  | Index_state : Oid.t -> index_state request
  | View_index : Oid.t -> index_state request
  | Names : Oid.t * string -> file_names request
  | Locate : Oid.t * Symbol_query.t -> location list request
  | List_branches : branch list request
  | Show_branch : string -> branch_detail request
  | Diff : diff request
  | Blob : Blob_id.t -> string request
  | Keymap : keymap request
  | Themes : themes request
  | Viewed : Review_id.t -> viewed_files request
  | Mark_viewed : Review_id.t * string -> viewed_files request
  | Unmark_viewed : Review_id.t * string -> viewed_files request

type any_request = Any : _ request -> any_request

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
  let on_entry r e f =
    let* r = review r in
    let* e = num Draft_entry_id.of_int e in
    Some (f (r, e))
  in
  match (meth, path) with
  | `GET, [ "api"; "me" ] -> Some (Any Me)
  | `GET, [ "api"; "repository" ] -> Some (Any Repository)
  | `GET, [ "api"; "authors" ] -> Some (Any List_authors)
  | `POST, [ "api"; "reviews" ] -> Some (Any Create_review)
  | `GET, [ "api"; "reviews" ] -> Some (Any List_reviews)
  | `GET, [ "api"; "reviews"; r ] -> on_review r (fun r -> Any (Show_review r))
  | `PATCH, [ "api"; "reviews"; r ] ->
      on_review r (fun r -> Any (Patch_review r))
  | `GET, [ "api"; "reviews"; r; "threads" ] ->
      on_review r (fun r -> Any (List_threads r))
  | `GET, [ "api"; "reviews"; r; "threads"; n ] ->
      on_thread r n (fun (r, n) -> Any (Show_thread (r, n)))
  | `GET, [ "api"; "reviews"; r; "draft" ] ->
      on_review r (fun r -> Any (Show_draft r))
  | `POST, [ "api"; "reviews"; r; "draft"; "entries" ] ->
      on_review r (fun r -> Any (Add_entry r))
  | `PATCH, [ "api"; "reviews"; r; "draft"; "entries"; e ] ->
      on_entry r e (fun (r, e) -> Any (Edit_entry (r, e)))
  | `DELETE, [ "api"; "reviews"; r; "draft"; "entries"; e ] ->
      on_entry r e (fun (r, e) -> Any (Discard (r, e)))
  | `GET, [ "api"; "reviews"; r; "viewed" ] ->
      on_review r (fun r -> Any (Viewed r))
  | `PUT, "api" :: "reviews" :: r :: "viewed" :: (_ :: _ as file) ->
      on_review r (fun r -> Any (Mark_viewed (r, String.concat "/" file)))
  | `DELETE, "api" :: "reviews" :: r :: "viewed" :: (_ :: _ as file) ->
      on_review r (fun r -> Any (Unmark_viewed (r, String.concat "/" file)))
  | `POST, [ "api"; "reviews"; r; "batches" ] ->
      on_review r (fun r -> Any (Create_batch r))
  | `GET, [ "api"; "events" ] -> Some (Any Events)
  | `GET, [ "api"; "events"; "latest" ] -> Some (Any Latest_event)
  | `GET, [ "api"; "commits" ] -> Some (Any Commits)
  | `GET, [ "api"; "commits"; c ] ->
      Option.map (fun c -> Any (Show_commit c)) (Oid.of_hex c)
  | `GET, "api" :: "commits" :: c :: "files" :: (_ :: _ as file) ->
      Option.map
        (fun c -> Any (Show_file (c, String.concat "/" file)))
        (Oid.of_hex c)
  | `GET, "api" :: "commits" :: c :: "names" :: (_ :: _ as file) ->
      Option.map
        (fun c -> Any (Names (c, String.concat "/" file)))
        (Oid.of_hex c)
  | `GET, [ "api"; "commits"; c; "index" ] ->
      Option.map (fun c -> Any (Index_state c)) (Oid.of_hex c)
  | `POST, [ "api"; "commits"; c; "index" ] ->
      Option.map (fun c -> Any (View_index c)) (Oid.of_hex c)
  | `GET, [ "api"; "commits"; c; q ] ->
      let* commit = Oid.of_hex c in
      let* query = Symbol_query.of_string q in
      Some (Any (Locate (commit, query)))
  | `GET, [ "api"; "branches" ] -> Some (Any List_branches)
  | `GET, "api" :: "branches" :: (_ :: _ as name) ->
      Some (Any (Show_branch (String.concat "/" name)))
  | `GET, [ "api"; "diff" ] -> Some (Any Diff)
  | `GET, [ "api"; "blobs"; b ] ->
      Option.map (fun b -> Any (Blob b)) (Blob_id.of_hex b)
  | `GET, [ "api"; "keymap" ] -> Some (Any Keymap)
  | `GET, [ "api"; "themes" ] -> Some (Any Themes)
  | _ -> None

let status : Error.t -> Http.Status.t = function
  | Review_not_found _ | Thread_not_found _ | Draft_entry_not_found _
  | No_route _ ->
      `Not_found
  | Author_only _ | Reviewer_only _ | Host_not_allowed _ | Origin_not_allowed _
    ->
      `Forbidden
  | Commit_not_found _ | Commit_not_indexed _ | File_not_found _
  | Blob_not_found _ | Branch_not_found _ ->
      `Not_found
  | Review_closed _ | Invalid_thread_transition _ | Detached_head
  | No_merge_base _ | Author_kind_mismatch _ | Open_review_exists _
  | Nothing_to_submit _ ->
      `Conflict
  | Invalid_line_range _ | Lines_out_of_range _ | Path_not_in_revision _
  | Review_state_not_settable _ ->
      `Unprocessable_entity
  | Invalid_body _ | Invalid_query _ | Missing_query _ -> `Bad_request
  | Git_failed _ | Schema_mismatch _ | No_author | Agent_needs_name
  | Unknown_key_action _ | Invalid_key _ | Key_bound_twice _
  | Unknown_theme_setting _ | Unknown_theme _ | Invalid_port _ | Port_in_use _
  | Language_server_failed _ | No_files_to_index _ | No_index_command
  | Invalid_index_approval _ | Index_command_not_allowed _ | Uncommitted_changes
  | Changed_while_indexing | Index_command_failed _ | No_scip_files _
  | Invalid_scip_file _ ->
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

let positive s =
  Option.bind (int_of_string_opt s) (fun n -> if n >= 1 then Some n else None)

let from_zero s =
  Option.bind (int_of_string_opt s) (fun n -> if n >= 0 then Some n else None)

let position s = Option.map Event_seq.of_int (from_zero s)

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
  Core.events_since t.env after ~limit

let required uri name of_string =
  match query uri name of_string with
  | Some v -> v
  | None -> Error.fail (Missing_query name)

let range uri = (required uri "from" Oid.of_hex, required uri "to" Oid.of_hex)

let start_thread env rid (r : new_thread_request) =
  Core.comment env rid
    {
      path = r.path;
      side = r.side;
      lines = { first = r.line_start; last = r.line_end };
      body = r.body;
      suggestion = r.suggestion;
    }

let add_entry env rid body =
  match parse Api_j.draft_request_of_string body with
  | `Start_thread r -> start_thread env rid r
  | `Reply r ->
      Core.reply env rid r.thread ~body:r.body ~suggestion:r.suggestion
  | `Set_state c -> Core.set_state env rid c.thread c.state ~body:c.body

let edit_entry env rid entry body =
  let patch = parse Api_j.draft_entry_patch_of_string body in
  Core.edit env rid entry ~body:patch.body

let create_review env body =
  let r = parse Api_j.review_request_of_string body in
  let env =
    match r.author with Some a -> Core.acting_as env a | None -> env
  in
  Core.request env ~head:r.branch ~title:r.title ~body:r.body
    ~base:(Option.value r.base ~default:Core.default_base)
    ()

let patch_review env rid body =
  match (parse Api_j.review_patch_of_string body).state with
  | `Closed -> Core.close env rid
  | (`Open | `Approved) as state -> Error.fail (Review_state_not_settable state)

let mark_viewed env rid path body =
  let blobs = parse Api_j.file_blobs_of_string body in
  Core.mark_viewed env rid { path; blobs }

let create_batch env rid body =
  let r = parse Api_j.batch_request_of_string body in
  Core.submit env rid r.verdict ~body:r.body

let locate t uri commit query =
  Core.locate t.env commit query
    ~path:(required uri "path" Option.some)
    {
      line = required uri "line" from_zero;
      character = required uri "character" from_zero;
    }

let answer : type a. t -> Uri.t -> string -> a request -> a =
 fun t uri body -> function
  | Me -> Core.actor t.env
  | Repository -> Core.repository t.env
  | List_authors -> Core.authors t.env
  | Create_review -> create_review t.env body
  | List_reviews ->
      Core.list t.env (query uri "state" Review_state_kind.of_string)
  | Show_review rid -> Core.show t.env rid
  | Patch_review rid -> patch_review t.env rid body
  | List_threads rid ->
      Core.threads t.env rid (query uri "state" Thread_state.of_string)
  | Show_thread (rid, tn) -> Core.thread t.env rid tn
  | Show_draft rid -> Core.draft t.env rid
  | Add_entry rid -> add_entry t.env rid body
  | Edit_entry (rid, e) -> edit_entry t.env rid e body
  | Discard (rid, e) -> Core.discard t.env rid e
  | Create_batch rid -> create_batch t.env rid body
  | Events -> events t uri
  | Latest_event -> Core.latest_event t.env
  | Commits ->
      let from, to_ = range uri in
      Core.commits t.env ~from ~to_
  | Show_commit oid -> Core.commit t.env oid
  | Show_file (commit, path) -> Core.file t.env commit path
  | Index_state commit -> Auto_index.state t.auto_index commit
  | View_index commit -> Auto_index.view t.auto_index commit
  | Names (commit, path) -> Core.names t.env commit ~path
  | Locate (commit, query) -> locate t uri commit query
  | List_branches -> Core.branches t.env
  | Show_branch name -> Core.branch t.env name
  | Diff ->
      let from, to_ = range uri in
      Core.diff t.env ~from ~to_
  | Blob b -> Core.blob t.env b
  | Keymap -> t.keymap
  | Themes -> t.themes
  | Viewed rid -> Core.viewed t.env rid
  | Mark_viewed (rid, path) -> mark_viewed t.env rid path body
  | Unmark_viewed (rid, path) -> Core.unmark_viewed t.env rid path

let fresh write x = json `OK (write x)

(* An answer named by object ids, which never changes. *)
let lasting media body = { status = `OK; media; caching = Immutable; body }

let encode : type a. a request -> a -> response = function
  | Me -> fresh (Api_j.string_of_author ?len:None)
  | Repository -> fresh (Api_j.string_of_repository ?len:None)
  | List_authors -> fresh (json_list Api_j.write_author)
  | Create_review -> fresh (Api_j.string_of_review ?len:None)
  | List_reviews -> fresh (json_list Api_j.write_review_summary)
  | Show_review _ -> fresh (Api_j.string_of_review_detail ?len:None)
  | Patch_review _ -> fresh (Api_j.string_of_review ?len:None)
  | List_threads _ -> fresh (json_list Api_j.write_thread)
  | Show_thread _ -> fresh (Api_j.string_of_thread ?len:None)
  | Show_draft _ -> fresh (Api_j.string_of_draft ?len:None)
  | Add_entry _ -> fresh (Api_j.string_of_draft_entry ?len:None)
  | Edit_entry _ -> fresh (Api_j.string_of_draft_entry ?len:None)
  | Discard _ -> fresh (Api_j.string_of_draft ?len:None)
  | Create_batch _ -> fresh (Api_j.string_of_submitted ?len:None)
  | Events -> fresh (Api_j.string_of_event_page ?len:None)
  | Latest_event -> fresh (Api_j.string_of_event_page ?len:None)
  | Commits -> fun cs -> lasting Json (json_list Api_j.write_commit cs)
  | Show_commit _ -> fun c -> lasting Json (Api_j.string_of_commit c)
  | Show_file _ -> fun f -> lasting Json (Api_j.string_of_file_version f)
  | Index_state _ -> fresh (Api_j.string_of_index_state ?len:None)
  | View_index _ -> fresh (Api_j.string_of_index_state ?len:None)
  | Names _ -> fresh (Api_j.string_of_file_names ?len:None)
  | Locate _ -> fresh (json_list Api_j.write_location)
  | List_branches -> fresh (json_list Api_j.write_branch)
  | Show_branch _ -> fresh (Api_j.string_of_branch_detail ?len:None)
  | Diff -> fun d -> lasting Json (Api_j.string_of_diff d)
  | Blob _ -> lasting Binary
  | Keymap -> fresh (Api_j.string_of_keymap ?len:None)
  | Themes -> fresh (Api_j.string_of_themes ?len:None)
  | Viewed _ -> fresh (Api_j.string_of_viewed_files ?len:None)
  | Mark_viewed _ -> fresh (Api_j.string_of_viewed_files ?len:None)
  | Unmark_viewed _ -> fresh (Api_j.string_of_viewed_files ?len:None)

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

let no_route meth uri =
  Error.fail (No_route (Http.Method.to_string meth, Uri.path uri))

let api t meth uri path body =
  match route meth path with
  | Some (Any r) -> encode r (answer t uri body r)
  | None -> no_route meth uri

let about request =
  Logs.Tag.(
    empty
    |> add method_field (Http.Method.to_string (Http.Request.meth request))
    |> add target_field (Http.Request.resource request))

let log_refused request e =
  Log.info (fun m ->
      m "refused a request"
        ~tags:Logs.Tag.(about request |> add refusal_field (Error.kind e)))

(* A request that takes this long is logged at info, not debug. *)
let slow = Mtime.Span.(1 * s)

let log_answered request (response : response) elapsed =
  let level : Logs.level =
    if Mtime.Span.is_longer elapsed ~than:slow then Info else Debug
  in
  Log.msg level (fun m ->
      m "answered a request"
        ~tags:
          Logs.Tag.(
            about request
            |> add status_field (Http.Status.to_int response.status)
            |> add Logging.duration elapsed))

(* Ends the connection of a request whose failure is already logged. *)
exception Failed_to_answer

let log_failed request e backtrace =
  Log.err (fun m ->
      m "failed to answer a request"
        ~tags:
          Logs.Tag.(
            about request |> add Logging.error e
            |> add backtrace_field (Printexc.raw_backtrace_to_string backtrace)))

let log_broken_connection = function
  | Failed_to_answer -> ()
  | e ->
      Log.warn (fun m ->
          m "a connection failed" ~tags:Logs.Tag.(empty |> add Logging.error e))

let handle t (request : Http.Request.t) body =
  let headers = Http.Request.headers request in
  let uri = Uri.of_string (Http.Request.resource request) in
  let meth = Http.Request.meth request in
  let path =
    List.filter_map
      (fun s -> if s = "" then None else Some (Uri.pct_decode s))
      (String.split_on_char '/' (Uri.path uri))
  in
  match
    require_host t headers;
    require_origin t headers;
    match (meth, path) with
    | _, "api" :: _ -> api t meth uri path body
    | `GET, _ -> asset path
    | _, _ -> no_route meth uri
  with
  | response -> response
  | exception Error.Error e ->
      log_refused request e;
      json (status e) (Yojson.Safe.to_string (Error.json e))

(* A request that declares no length has no body (RFC 9112, 6.3); cohttp
   would read one until the connection closes. *)
let read_body request body =
  match Http.Request.has_body request with
  | `Yes -> Eio.Buf_read.(parse_exn take_all) body ~max_size:(64 * 1024 * 1024)
  | `No | `Unknown -> ""

(* Answers a request, logging how it went. *)
let answer_logged t request body =
  t.requests <- t.requests + 1;
  Logging.with_fields Logs.Tag.(empty |> add request_field t.requests)
  @@ fun () ->
  let elapsed = Logging.stopwatch () in
  match handle t request body with
  | response ->
      log_answered request response (elapsed ());
      response
  | exception (Eio.Cancel.Cancelled _ as e) -> raise e
  | exception e ->
      log_failed request e (Printexc.get_raw_backtrace ());
      raise Failed_to_answer

let run env ~clock ~auto_index ~keymap ~themes ?stop socket =
  let p = port socket in
  let t =
    {
      env;
      auto_index;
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
    let r = answer_logged t request (read_body request body) in
    let headers =
      Http.Header.of_list
        [
          ("content-type", media_type r.media);
          ("cache-control", cache_control r.caching);
        ]
    in
    Cohttp_eio.Server.respond_string ~headers ~status:r.status ~body:r.body ()
  in
  let on_error = log_broken_connection in
  match stop with
  | Some stop ->
      Cohttp_eio.Server.run ~stop ~on_error socket
        (Cohttp_eio.Server.make ~callback ())
  | None ->
      Cohttp_eio.Server.run ~on_error socket
        (Cohttp_eio.Server.make ~callback ())
