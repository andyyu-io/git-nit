open Model
open Review
open Types
open Fixtures

let agent : author = { name = Author.of_string "agent"; kind = `Agent }
let you : author = { name = Author.of_string "you"; kind = `Person }

type fetched = {
  status : int;
  content_type : string option;
  cache_control : string option;
  body : string;
}

type server = {
  fetch : string -> fetched;  (** A GET of a path, with the headers we check. *)
  call :
    ?headers:(string * string) list ->
    ?body:string ->
    Http.Method.t ->
    string ->
    int * string;
      (** Status and body of a request to a path. *)
  as_ : 'a. author -> (Session.t -> 'a) -> 'a;
      (** Act through the operations, as another process would. *)
  host : string;  (** What [Host] should say. *)
  dir : string;  (** The repository. *)
  raw : string -> string;
      (** Send a request as written; the response's status line, or fail after 5
          s. *)
}

(* A server acting as [serving], [you] unless given, on a repository with one
   review by [agent], [config] in its git config, and an empty global one. *)
let with_server ?(serving = you) ?(config = "") f =
  with_global @@ fun () ->
  with_repo @@ fun dir ->
  local dir config;
  Eio_main.run @@ fun stdenv ->
  let as_ (who : author) g =
    Session.with_open stdenv ~dir:(Path.of_string dir) ~actor:(Named who) g
  in
  ignore
    ( as_ agent @@ fun session ->
      Reviews.request session ~title:"Change a" ~body:"" ~base:"main" () );
  as_ serving @@ fun session ->
  Eio.Switch.run @@ fun sw ->
  let net = Eio.Stdenv.net stdenv in
  let socket =
    Eio.Net.listen ~sw ~backlog:16 ~reuse_addr:true net
      (`Tcp (Eio.Net.Ipaddr.V4.loopback, 0))
  in
  let stop, stopped = Eio.Promise.create () in
  Eio.Fiber.fork ~sw (fun () ->
      Server.run session ~clock:(Eio.Stdenv.clock stdenv)
        ~auto_index:(Auto_index.create session)
        ~keymap:(Settings.keymap session) ~themes:(Settings.themes session)
        ~stop socket);
  let client = Cohttp_eio.Client.make ~https:None net in
  let base = Server.Listener.url socket in
  let request ?(headers = []) ?body meth path =
    Eio.Switch.run @@ fun sw ->
    let uri =
      Uri.of_string
        (Format.asprintf "%s%s" base
           (String.sub path 1 (String.length path - 1)))
    in
    let response, body =
      Cohttp_eio.Client.call client ~sw
        ~headers:(Http.Header.of_list headers)
        ?body:(Option.map Cohttp_eio.Body.of_string body)
        meth uri
    in
    let h = Http.Response.headers response in
    {
      status = Http.Status.to_int (Http.Response.status response);
      content_type = Http.Header.get h "content-type";
      cache_control = Http.Header.get h "cache-control";
      body = Eio.Buf_read.(parse_exn take_all) body ~max_size:max_int;
    }
  in
  let call ?headers ?body meth path =
    let r = request ?headers ?body meth path in
    (r.status, r.body)
  in
  let fetch path = request `GET path in
  let raw text =
    Eio.Time.with_timeout_exn (Eio.Stdenv.clock stdenv) 5.0 @@ fun () ->
    Eio.Switch.run @@ fun sw ->
    let flow = Eio.Net.connect ~sw net (Eio.Net.listening_addr socket) in
    Eio.Flow.copy_string text flow;
    String.trim
      (Eio.Buf_read.line (Eio.Buf_read.of_flow ~max_size:max_int flow))
  in
  Fun.protect ~finally:(fun () -> Eio.Promise.resolve stopped ()) @@ fun () ->
  let host =
    Format.asprintf "127.0.0.1:%d" (Option.get (Uri.port (Uri.of_string base)))
  in
  f { fetch; call; as_; host; dir; raw }

let int = Alcotest.int
let string = Alcotest.string

let ok (status, body) =
  if status <> 200 then Alcotest.failf "status %d: %s" status body;
  body

let get s path = ok (s.call `GET path)
let post s path body = ok (s.call ~body `POST path)

let fails status error (got, body) =
  Alcotest.check int "status" status got;
  Alcotest.check string "error"
    (Format.asprintf "%S" error)
    (field "error" (json_object body))

let kinds (page : event_page) =
  List.map
    (fun (e : logged_event) ->
      match e.event with
      | `Snapshot _ -> "snapshot"
      | `Batch _ -> "batch"
      | `Review_comment _ -> "review_comment"
      | `Closed _ -> "closed")
    page.events

let strings = Alcotest.(list string)
let page s path = Api_j.event_page_of_string (get s path)

let reviews_are_listed () =
  with_server @@ fun s ->
  let page = Api_j.review_page_of_string (get s "/api/reviews") in
  Alcotest.check int "one review" 1 (List.length page.reviews)

let drafting_and_submitting () =
  with_server @@ fun s ->
  ignore
    (post s "/api/reviews/1/draft/entries"
       {|{"kind": "start_thread", "path": "a.txt", "line_start": 2, "line_end": 2, "body": "why?"}|});
  let draft = Api_j.draft_of_string (get s "/api/reviews/1/draft") in
  Alcotest.check int "one entry" 1 (List.length draft.entries);
  let submitted =
    Api_j.submitted_of_string (post s "/api/reviews/1/batches" "{}")
  in
  Alcotest.check int "batch 1" 1 (Batch_no.to_int submitted.batch.n);
  let detail = Api_j.review_detail_of_string (get s "/api/reviews/1") in
  Alcotest.check int "one thread" 1 (List.length detail.threads)

let commenting_on_a_review () =
  with_server @@ fun s ->
  let path = "/api/reviews/1/comments" in
  let comment =
    Api_j.review_comment_of_string (post s path {|{"body": "Nice"}|})
  in
  Alcotest.check string "body" "Nice" comment.body;
  Alcotest.check strings "events"
    [ "snapshot"; "review_comment" ]
    (kinds (page s "/api/events?after=0"));
  fails 400 "invalid_body" (s.call ~body:"{}" `POST path);
  fails 404 "review_not_found"
    (s.call ~body:{|{"body": "x"}|} `POST "/api/reviews/99/comments")

let editing_a_draft_entry () =
  with_server @@ fun s ->
  let entry =
    Api_j.draft_entry_of_string
      (post s "/api/reviews/1/draft/entries"
         {|{"kind": "start_thread", "path": "a.txt", "line_start": 2, "line_end": 2, "body": "wyh?"}|})
  in
  let path =
    Format.asprintf "/api/reviews/1/draft/entries/%a" Draft_entry_id.pp entry.id
  in
  let edited =
    Api_j.draft_entry_of_string
      (ok (s.call ~body:{|{"body": "why?"}|} `PATCH path))
  in
  (match edited.action with
  | `Start_thread t -> Alcotest.check string "body" "why?" t.body
  | `Reply _ | `Set_state _ -> Alcotest.fail "expected a new thread");
  fails 400 "invalid_body" (s.call ~body:"{}" `PATCH path);
  fails 404 "draft_entry_not_found"
    (s.call ~body:{|{"body": "x"}|} `PATCH "/api/reviews/1/draft/entries/99")

let events_include_your_own () =
  with_server @@ fun s ->
  ignore
    (post s "/api/reviews/1/draft/entries"
       {|{"kind": "start_thread", "path": "a.txt", "line_start": 2, "line_end": 2, "body": "why?"}|});
  ignore (post s "/api/reviews/1/batches" "{}");
  let p = page s "/api/events?after=0" in
  Alcotest.check strings "events" [ "snapshot"; "batch" ] (kinds p);
  Alcotest.check int "as of" 2 (Event_seq.to_int p.as_of);
  let latest = page s "/api/events/latest" in
  Alcotest.check int "latest" 2 (Event_seq.to_int latest.as_of);
  let none = page s "/api/events?after=2" in
  Alcotest.check strings "nothing new" [] (kinds none);
  Alcotest.check int "still as of" 2 (Event_seq.to_int none.as_of)

let events_from_other_processes () =
  with_server @@ fun s ->
  let from = (page s "/api/events/latest").as_of in
  s.as_ agent (fun session ->
      ignore (Reviews.close session (Review_id.of_int 1) `Cancelled));
  let p = page s (Format.asprintf "/api/events?after=%a" Event_seq.pp from) in
  Alcotest.check strings "events" [ "closed" ] (kinds p);
  match p.events with
  | [ { event = `Closed e; _ } ] ->
      Alcotest.check string "by" "agent" (Author.to_string e.closed.by.name)
  | _ -> Alcotest.fail "expected one closed event"

let events_come_in_pages () =
  with_server @@ fun s ->
  s.as_ agent (fun session ->
      ignore (Reviews.close session (Review_id.of_int 1) `Cancelled));
  let first = page s "/api/events?after=0&limit=1" in
  Alcotest.check strings "first page" [ "snapshot" ] (kinds first);
  let next =
    page s
      (Format.asprintf "/api/events?after=%a&limit=1" Event_seq.pp first.as_of)
  in
  Alcotest.check strings "second page" [ "closed" ] (kinds next)

let errors_have_a_status () =
  with_server @@ fun s ->
  fails 404 "review_not_found" (s.call `GET "/api/reviews/99");
  fails 404 "no_route" (s.call `GET "/api/nothing");
  fails 400 "invalid_body" (s.call ~body:"nope" `POST "/api/reviews/1/batches");
  let draft body = s.call ~body `POST "/api/reviews/1/draft/entries" in
  fails 400 "invalid_body" (draft {|{"thread": 1, "body": "no kind"}|});
  fails 400 "invalid_body" (draft {|{"kind": "nope", "thread": 1}|});
  fails 400 "invalid_body" (draft {|{"kind": "reply", "thread": 1}|});
  fails 400 "invalid_body"
    (draft
       {|{"kind": "start_thread", "path": "a.txt", "line_start": 0, "line_end": 1, "body": "why?"}|});
  fails 400 "invalid_query" (s.call `GET "/api/events?limit=0");
  fails 409 "nothing_to_submit"
    (s.call ~body:"{}" `POST "/api/reviews/1/batches")

let roles_are_enforced () =
  with_server @@ fun s ->
  ignore
    (post s "/api/reviews/1/draft/entries"
       {|{"kind": "start_thread", "path": "a.txt", "line_start": 2, "line_end": 2, "body": "why?"}|});
  ignore (post s "/api/reviews/1/batches" "{}");
  fails 403 "author_only"
    (s.call ~body:{|{"kind": "set_state", "thread": 1, "state": "addressed"}|}
       `POST "/api/reviews/1/draft/entries")

let the_repository_is_named () =
  with_server @@ fun s ->
  let r = Api_j.repository_of_string (get s "/api/repository") in
  Alcotest.check string "common dir"
    (git_out s.dir
       [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ])
    (Path.to_string r.common_dir)

let other_hosts_are_refused () =
  with_server @@ fun s ->
  fails 403 "host_not_allowed"
    (s.call ~headers:[ ("host", "evil.example") ] `GET "/api/reviews")

let other_origins_are_refused () =
  with_server @@ fun s ->
  fails 403 "origin_not_allowed"
    (s.call
       ~headers:[ ("origin", "http://evil.example") ]
       ~body:{|{"state": "cancelled"}|} `PATCH "/api/reviews/1")

let a_post_without_a_length_has_no_body () =
  with_server @@ fun s ->
  Alcotest.check string "status line" "HTTP/1.1 400 Bad Request"
    (s.raw
       (Format.asprintf
          "POST /api/reviews/1/batches HTTP/1.1\r\n\
           Host: %s\r\n\
           Connection: close\r\n\
           \r\n"
          s.host))

let with_published_thread f =
  with_server @@ fun s ->
  ignore
    (post s "/api/reviews/1/draft/entries"
       {|{"kind": "start_thread", "path": "a.txt", "line_start": 2, "line_end": 2, "body": "why?"}|});
  ignore (post s "/api/reviews/1/batches" "{}");
  f s

let a_thread_by_number () =
  with_published_thread @@ fun s ->
  let t = Api_j.thread_of_string (get s "/api/reviews/1/threads/1") in
  Alcotest.check string "path" "a.txt" (Path.to_string t.path);
  fails 404 "thread_not_found" (s.call `GET "/api/reviews/1/threads/2")

let resolving_with_a_comment () =
  with_published_thread @@ fun s ->
  ignore
    (post s "/api/reviews/1/draft/entries"
       {|{"kind": "set_state", "thread": 1, "state": "resolved", "body": "thanks"}|});
  ignore (post s "/api/reviews/1/batches" "{}");
  let t = Api_j.thread_of_string (get s "/api/reviews/1/threads/1") in
  Alcotest.check string "state" "resolved" (Thread_state.to_string t.state);
  Alcotest.(check (list string))
    "comments" [ "why?"; "thanks" ]
    (List.map (fun (c : comment) -> c.body) t.comments)

let a_transition_to_the_same_state_changes_nothing () =
  with_published_thread @@ fun s ->
  ignore
    (post s "/api/reviews/1/draft/entries"
       {|{"kind": "set_state", "thread": 1, "state": "open", "body": "still open"}|});
  ignore (post s "/api/reviews/1/batches" "{}");
  let t = Api_j.thread_of_string (get s "/api/reviews/1/threads/1") in
  Alcotest.check string "state" "open" (Thread_state.to_string t.state);
  Alcotest.(check (list string))
    "comments" [ "why?"; "still open" ]
    (List.map (fun (c : comment) -> c.body) t.comments)

let a_closed_review_takes_no_comments () =
  with_server @@ fun s ->
  ignore (ok (s.call ~body:{|{"state": "cancelled"}|} `PATCH "/api/reviews/1"));
  fails 409 "review_closed"
    (s.call
       ~body:
         {|{"kind": "start_thread", "path": "a.txt", "line_start": 2, "line_end": 2, "body": "why?"}|}
       `POST "/api/reviews/1/draft/entries")

let closer_of state =
  Option.map
    (fun (c : closure) -> Author.to_string c.by.name)
    (Review_state.closure state)

let ids_of body =
  List.map
    (fun (r : review_summary) -> Review_id.to_int r.id)
    (Api_j.review_page_of_string body).reviews

let patching_a_review () =
  with_server @@ fun s ->
  fails 400 "invalid_body"
    (s.call ~body:{|{"state": "approved"}|} `PATCH "/api/reviews/1");
  let closed =
    Api_j.review_of_string
      (ok (s.call ~body:{|{"state": "cancelled"}|} `PATCH "/api/reviews/1"))
  in
  Alcotest.(check (option string))
    "closed by a reviewer" (Some "you") (closer_of closed.state);
  let detail = Api_j.review_detail_of_string (get s "/api/reviews/1") in
  Alcotest.(check (option string))
    "who closed it" (Some "you") (closer_of detail.state);
  Alcotest.(check (list int))
    "listed as cancelled" [ 1 ]
    (ids_of (get s "/api/reviews?state=cancelled"));
  Alcotest.(check (list int))
    "not listed as open" []
    (ids_of (get s "/api/reviews?state=open"));
  fails 409 "review_closed"
    (s.call ~body:{|{"state": "cancelled"}|} `PATCH "/api/reviews/1")

let patching_a_description () =
  with_server @@ fun s ->
  let patch review body =
    s.call ~body `PATCH (Format.asprintf "/api/reviews/%d" review)
  in
  fails 403 "author_only" (patch 1 {|{"body": "Why"}|});
  fails 400 "invalid_body" (patch 1 "{}");
  sh s.dir "git branch topic main";
  ignore (post s "/api/reviews" {|{"title": "Topic", "branch": "topic"}|});
  let edited = Api_j.review_of_string (ok (patch 2 {|{"body": "Why"}|})) in
  Alcotest.check string "edited" "Why" edited.body;
  Alcotest.(check (option string)) "still open" None (closer_of edited.state);
  fails 400 "invalid_body"
    (patch 2 {|{"state": "approved", "body": "Not this"}|});
  let shown () = Api_j.review_detail_of_string (get s "/api/reviews/2") in
  Alcotest.check string "not half applied" "Why" (shown ()).body;
  ignore (ok (patch 2 {|{"state": "cancelled", "body": "Done"}|}));
  Alcotest.check string "both, the description" "Done" (shown ()).body;
  Alcotest.(check (option string))
    "both, the state" (Some "you")
    (closer_of (shown ()).state);
  fails 409 "review_closed" (patch 2 {|{"body": "Too late"}|})

let the_state_carries_the_closer () =
  with_server @@ fun s ->
  let review () = json_object (get s "/api/reviews/1") in
  Alcotest.check string "open" {|"open"|} (field "state" (review ()));
  ignore (ok (s.call ~body:{|{"state": "cancelled"}|} `PATCH "/api/reviews/1"));
  let r = review () in
  Alcotest.(check bool)
    "no closed field beside the state" false
    (List.mem_assoc "closed" r);
  let state = json_object (field "state" r) in
  Alcotest.check strings "tagged closed" [ "closed" ] (List.map fst state);
  let closure = json_object (field "closed" state) in
  Alcotest.check strings "how, who and when" [ "outcome"; "by"; "at" ]
    (List.map fst closure);
  Alcotest.check string "by" {|"you"|}
    (field "name" (json_object (field "by" closure)));
  Alcotest.check string "listed the same" (field "state" r)
    (match
       get s "/api/reviews" |> json_object |> field "reviews"
       |> Yojson.Safe.from_string |> Yojson.Safe.Util.to_list
     with
    | [ `Assoc summary ] -> field "state" summary
    | _ -> Alcotest.fail "expected one review")

let content_type = Alcotest.(option string)

let the_page_is_served () =
  with_server @@ fun s ->
  let r = s.fetch "/" in
  Alcotest.check int "status" 200 r.status;
  Alcotest.check content_type "type" (Some "text/html; charset=utf-8")
    r.content_type;
  Alcotest.check content_type "cache" (Some "no-store") r.cache_control;
  Alcotest.check Alcotest.bool "the app's root" true
    (Str_contains.contains r.body {|<div id="root">|})

let pages_of_the_app_are_the_page () =
  with_server @@ fun s ->
  Alcotest.check string "a review's page" (s.fetch "/").body
    (s.fetch "/reviews/1").body

(* The script index.html loads, as Vite names it. *)
let script_of index =
  let prefix = {|src="/assets/|} in
  let rec find i =
    if String.sub index i (String.length prefix) = prefix then i + 5
    else find (i + 1)
  in
  let start = find 0 in
  String.sub index start (String.index_from index start '"' - start)

let assets_are_kept () =
  with_server @@ fun s ->
  let r = s.fetch (script_of (s.fetch "/").body) in
  Alcotest.check int "status" 200 r.status;
  Alcotest.check content_type "type" (Some "text/javascript; charset=utf-8")
    r.content_type;
  Alcotest.check content_type "cache"
    (Some "public, max-age=31536000, immutable") r.cache_control

let unknown_api_paths_are_errors () =
  with_server @@ fun s ->
  fails 404 "no_route" (s.call `GET "/api/nothing");
  fails 404 "no_route" (s.call ~body:"" `POST "/reviews/1")

let rev s rev = git_out s.dir [ "rev-parse"; rev ]

let diffs_and_commits_by_id () =
  with_server @@ fun s ->
  let range =
    Format.asprintf "from=%s&to=%s" (rev s "main") (rev s "feature")
  in
  let d = Api_j.diff_of_string (get s (Format.asprintf "/api/diff?%s" range)) in
  Alcotest.check int "files" 1 (List.length d.files);
  let r = s.fetch (Format.asprintf "/api/commits?%s" range) in
  Alcotest.check content_type "cache"
    (Some "public, max-age=31536000, immutable") r.cache_control;
  Alcotest.check int "commits" 1
    (List.length (Yojson.Safe.Util.to_list (Yojson.Safe.from_string r.body)))

let a_range_needs_both_ends () =
  with_server @@ fun s ->
  fails 400 "missing_query"
    (s.call `GET (Format.asprintf "/api/diff?from=%s" (rev s "main")));
  fails 400 "invalid_query"
    (s.call `GET (Format.asprintf "/api/diff?from=main&to=%s" (rev s "main")));
  fails 404 "commit_not_found"
    (s.call `GET
       (Format.asprintf "/api/commits?from=%s&to=%s" (String.make 40 'b')
          (rev s "main")))

let me_is_who_the_server_acts_as () =
  with_server (fun s ->
      Alcotest.check string "a person" {|{"name":"you","kind":"person"}|}
        (get s "/api/me"));
  with_server ~serving:{ name = Author.of_string "bot"; kind = `Agent }
  @@ fun s ->
  Alcotest.check string "an agent" {|{"name":"bot","kind":"agent"}|}
    (get s "/api/me")

let authors_carry_their_kind () =
  with_published_thread @@ fun s ->
  let detail = Api_j.review_detail_of_string (get s "/api/reviews/1") in
  Alcotest.check string "review author" "agent"
    (Author_kind.to_string detail.author.kind);
  Alcotest.check string "batch author" "person"
    (Author_kind.to_string (List.hd detail.batches).author.kind);
  let j = json_object (get s "/api/reviews/1/threads/1") in
  Alcotest.check string "thread starter" {|{"name":"you","kind":"person"}|}
    (field "created_by" j)

let acting_as_another_kind_conflicts () =
  with_server ~serving:{ name = Author.of_string "agent"; kind = `Person }
  @@ fun s ->
  fails 409 "author_kind_mismatch"
    (s.call
       ~body:
         {|{"kind": "start_thread", "path": "a.txt", "line_start": 2, "line_end": 2, "body": "why?"}|}
       `POST "/api/reviews/1/draft/entries")

let blobs_are_raw () =
  with_server @@ fun s ->
  let r = s.fetch (Format.asprintf "/api/blobs/%s" (rev s "main:b.txt")) in
  Alcotest.check int "status" 200 r.status;
  Alcotest.check string "contents" "bee\n" r.body;
  Alcotest.check content_type "type" (Some "application/octet-stream")
    r.content_type;
  fails 404 "blob_not_found"
    (s.call `GET (Format.asprintf "/api/blobs/%s" (String.make 40 'c')));
  fails 404 "no_route" (s.call `GET "/api/blobs/HEAD")

let a_commit_by_id () =
  with_server @@ fun s ->
  let r = s.fetch (Format.asprintf "/api/commits/%s" (rev s "feature")) in
  Alcotest.check int "status" 200 r.status;
  Alcotest.check string "subject" "change"
    (Api_j.commit_of_string r.body).subject;
  Alcotest.check content_type "cache"
    (Some "public, max-age=31536000, immutable") r.cache_control;
  fails 404 "commit_not_found"
    (s.call `GET (Format.asprintf "/api/commits/%s" (String.make 40 'd')));
  fails 404 "no_route" (s.call `GET "/api/commits/HEAD")

let a_file_at_a_commit () =
  with_server @@ fun s ->
  sh s.dir
    "git checkout -q main && mkdir 'a dir' && echo x > 'a dir/é#.txt' && git \
     add -A && git commit -q -m dir";
  let at commit path =
    s.fetch (Format.asprintf "/api/commits/%s/files/%s" (rev s commit) path)
  in
  let r = at "main" "a%20dir/%C3%A9%23.txt" in
  let file = Api_j.file_version_of_string r.body in
  Alcotest.check string "path" "a dir/é#.txt" (Path.to_string file.path);
  Alcotest.check string "contents" "x\n"
    (get s (Format.asprintf "/api/blobs/%a" Blob_id.pp file.blob));
  Alcotest.check content_type "cache"
    (Some "public, max-age=31536000, immutable") r.cache_control;
  let missing commit path =
    let r = at commit path in
    fails 404 "file_not_found" (r.status, r.body)
  in
  missing "feature" "a%20dir/%C3%A9%23.txt";
  missing "main" "a%20dir";
  missing "main" "none.txt";
  fails 404 "commit_not_found"
    (s.call `GET
       (Format.asprintf "/api/commits/%s/files/a.txt" (String.make 40 'd')))

let lists_come_in_pages () =
  with_server @@ fun s ->
  sh s.dir "git branch topic main";
  ignore
    (post s "/api/reviews" {|{"title": "Two", "body": "", "branch": "topic"}|});
  let reviews query =
    Api_j.review_page_of_string
      (get s (Format.asprintf "/api/reviews?limit=1%s" query))
  in
  let ids (page : review_page) =
    List.map (fun (r : review_summary) -> Review_id.to_int r.id) page.reviews
  in
  let ints = Alcotest.(list int) in
  let first = reviews "" in
  Alcotest.check ints "newest" [ 2 ] (ids first);
  let after = Review_cursor.to_string (Option.get first.next) in
  let second = reviews (Format.asprintf "&after=%s" (Uri.pct_encode after)) in
  Alcotest.check ints "then the other" [ 1 ] (ids second);
  Alcotest.(check bool) "the last page" true (Option.is_none second.next);
  Alcotest.check ints "oldest" [ 1 ]
    (ids (reviews "&sort=updated&direction=asc"));
  let branches =
    Api_j.branch_page_of_string (get s "/api/branches?limit=2&direction=asc")
  in
  Alcotest.check int "branches" 2 (List.length branches.branches);
  Alcotest.(check bool) "more branches" true (Option.is_some branches.next);
  Alcotest.check string "counts" {|{"open":2,"merged":0,"cancelled":0}|}
    (get s "/api/reviews/counts");
  let refused query = fails 400 "invalid_query" (s.call `GET query) in
  refused "/api/reviews?sort=size";
  refused "/api/reviews?state=closed";
  refused "/api/reviews?decision=maybe";
  refused "/api/reviews?direction=up";
  refused "/api/reviews?limit=0";
  refused "/api/reviews?after=2";
  refused
    (Format.asprintf "/api/reviews?sort=updated&after=%s" (Uri.pct_encode after));
  refused "/api/branches?direction=up";
  refused "/api/branches?limit=0";
  refused "/api/branches?after=main"

let branches_by_name () =
  with_server @@ fun s ->
  sh s.dir "git branch topic/x main";
  let names =
    List.map
      (fun (b : branch) -> b.name)
      (Api_j.branch_page_of_string (get s "/api/branches")).branches
  in
  Alcotest.check
    Alcotest.(list string)
    "names"
    [ "feature"; "main"; "topic/x" ]
    (List.sort String.compare names);
  let feature = Api_j.branch_detail_of_string (get s "/api/branches/feature") in
  Alcotest.check
    Alcotest.(option int)
    "review" (Some 1)
    (Option.map Review_id.to_int feature.review);
  let topic = Api_j.branch_detail_of_string (get s "/api/branches/topic/x") in
  Alcotest.check
    Alcotest.(option int)
    "no commits of its own" (Some 0)
    (Option.map List.length topic.commits);
  fails 404 "branch_not_found" (s.call `GET "/api/branches/nope")

let requesting_a_review () =
  with_server @@ fun s ->
  sh s.dir "git branch topic main";
  let r =
    Api_j.review_of_string
      (post s "/api/reviews"
         {|{"title": "Topic", "body": "Why", "branch": "topic"}|})
  in
  Alcotest.check string "author" {|{"name":"you","kind":"person"}|}
    (Api_j.string_of_author r.author);
  Alcotest.check string "branch" "topic" r.branch;
  Alcotest.check string "base" "main" r.base;
  Alcotest.check string "body" "Why" r.body;
  let topic = Api_j.branch_detail_of_string (get s "/api/branches/topic") in
  Alcotest.check
    Alcotest.(option int)
    "the branch has it"
    (Some (Review_id.to_int r.id))
    (Option.map Review_id.to_int topic.review)

let requesting_for_an_agent () =
  with_server @@ fun s ->
  sh s.dir "git branch topic main";
  let r =
    Api_j.review_of_string
      (post s "/api/reviews"
         {|{"title": "Topic", "branch": "topic", "base": "feature", "author": {"name": "bot", "kind": "agent"}}|})
  in
  Alcotest.check string "author" {|{"name":"bot","kind":"agent"}|}
    (Api_j.string_of_author r.author);
  Alcotest.check string "base" "feature" r.base;
  Alcotest.check string "me is still you" {|{"name":"you","kind":"person"}|}
    (get s "/api/me");
  let detail =
    Api_j.review_detail_of_string
      (get s (Format.asprintf "/api/reviews/%a" Review_id.pp r.id))
  in
  Alcotest.check
    Alcotest.(list string)
    "you may review it"
    [ "comment"; "approve"; "request_changes" ]
    (List.map Verdict.to_string detail.verdicts)

let requesting_errors () =
  with_server @@ fun s ->
  sh s.dir "git branch topic main";
  let request body = s.call ~body `POST "/api/reviews" in
  fails 409 "open_review_exists"
    (request {|{"title": "Again", "branch": "feature"}|});
  fails 409 "author_kind_mismatch"
    (request
       {|{"title": "T", "branch": "topic", "author": {"name": "agent", "kind": "person"}}|});
  fails 404 "branch_not_found" (request {|{"title": "T", "branch": "nope"}|});
  fails 404 "branch_not_found"
    (request {|{"title": "T", "branch": "topic", "base": "nope"}|});
  fails 400 "invalid_body" (request {|{"branch": "topic"}|});
  let page = Api_j.review_page_of_string (get s "/api/reviews") in
  Alcotest.check int "none was opened" 1 (List.length page.reviews)

let authors_are_listed () =
  with_server @@ fun s ->
  let authors () =
    List.map
      (fun j ->
        Api_j.string_of_author
          (Api_j.author_of_string (Yojson.Safe.to_string j)))
      (Yojson.Safe.Util.to_list
         (Yojson.Safe.from_string (get s "/api/authors")))
  in
  Alcotest.check strings "before"
    [ {|{"name":"agent","kind":"agent"}|} ]
    (authors ());
  sh s.dir "git branch topic main";
  ignore
    (post s "/api/reviews"
       {|{"title": "Topic", "branch": "topic", "author": {"name": "bot", "kind": "agent"}}|});
  Alcotest.check strings "after"
    [ {|{"name":"agent","kind":"agent"}|}; {|{"name":"bot","kind":"agent"}|} ]
    (authors ())

let the_keymap_is_served () =
  with_server @@ fun s ->
  let k = Api_j.keymap_of_string (get s "/api/keymap") in
  Alcotest.check int "bindings"
    (List.length Key_action.all)
    (List.length k.bindings);
  match k.bindings with
  | { action = `Next_file; key = { name = `Char "j"; ctrl = false; _ } } :: _ ->
      ()
  | _ -> Alcotest.fail "expected next-file on j first"

let the_themes_are_served () =
  with_server
    ~config:
      {|[nit "theme"]
	dark = mine
[nit "theme.mine"]
	base = github-dark
	text = "#eeeeee"
|}
  @@ fun s ->
  let themes = Api_j.themes_of_string (get s "/api/themes") in
  let check name appearance text (theme : theme) =
    Alcotest.check string name appearance
      (Appearance.to_string theme.appearance);
    Alcotest.check string name text (Colour.to_string theme.colours.text)
  in
  check "light" "light" "#1f2328" themes.light;
  check "dark" "dark" "#eeeeee" themes.dark

let viewed_files () =
  with_server @@ fun s ->
  sh s.dir
    "mkdir -p 'my dir' && echo x > 'my dir/c d.txt' && git add -A && git \
     commit -q -m c";
  let blob = git_out s.dir [ "rev-parse"; "HEAD:my dir/c d.txt" ] in
  let files body =
    List.map
      (fun (f : viewed_file) ->
        Format.asprintf "%a %s" Path.pp f.path
          (Api_j.string_of_file_blobs f.blobs))
      (Api_j.viewed_files_of_string body).files
  in
  let file = "/api/reviews/1/viewed/my%20dir/c%20d.txt" in
  Alcotest.check strings "none yet" [] (files (get s "/api/reviews/1/viewed"));
  let older = git_out s.dir [ "rev-parse"; "HEAD:a.txt" ] in
  let tick body =
    let marked = [ Format.asprintf "my dir/c d.txt %s" body ] in
    Alcotest.check strings body marked (files (ok (s.call ~body `PUT file)));
    Alcotest.check strings "read back" marked
      (files (get s "/api/reviews/1/viewed"))
  in
  tick (Format.asprintf {|{"added":"%s"}|} blob);
  tick (Format.asprintf {|{"deleted":"%s"}|} older);
  tick
    (Format.asprintf {|{"changed":{"old_blob":"%s","new_blob":"%s"}}|} older
       blob);
  Alcotest.check strings "unmarked" [] (files (ok (s.call `DELETE file)));
  fails 400 "invalid_body" (s.call ~body:"nope" `PUT file);
  fails 400 "invalid_body" (s.call ~body:"{}" `PUT file);
  fails 400 "invalid_body"
    (s.call ~body:(Format.asprintf {|{"new_blob":"%s"}|} blob) `PUT file);
  fails 404 "review_not_found" (s.call `GET "/api/reviews/9/viewed")

let tests =
  [
    case "viewed files" viewed_files;
    case "reviews are listed" reviews_are_listed;
    case "drafting and submitting" drafting_and_submitting;
    case "commenting on a review" commenting_on_a_review;
    case "editing a draft entry" editing_a_draft_entry;
    case "events include your own" events_include_your_own;
    case "events from other processes" events_from_other_processes;
    case "events come in pages" events_come_in_pages;
    case "errors have a status" errors_have_a_status;
    case "roles are enforced" roles_are_enforced;
    case "the repository is named" the_repository_is_named;
    case "other hosts are refused" other_hosts_are_refused;
    case "other origins are refused" other_origins_are_refused;
    case "a thread by number" a_thread_by_number;
    case "resolving with a comment" resolving_with_a_comment;
    case "a transition to the same state changes nothing"
      a_transition_to_the_same_state_changes_nothing;
    case "a closed review takes no comments" a_closed_review_takes_no_comments;
    case "the state carries the closer" the_state_carries_the_closer;
    case "patching a review" patching_a_review;
    case "patching a description" patching_a_description;
    case "a POST without a length has no body"
      a_post_without_a_length_has_no_body;
    case "the page is served" the_page_is_served;
    case "pages of the app are the page" pages_of_the_app_are_the_page;
    case "assets are kept" assets_are_kept;
    case "unknown api paths are errors" unknown_api_paths_are_errors;
    case "diffs and commits by id" diffs_and_commits_by_id;
    case "a range needs both ends" a_range_needs_both_ends;
    case "blobs are raw" blobs_are_raw;
    case "me is who the server acts as" me_is_who_the_server_acts_as;
    case "authors carry their kind" authors_carry_their_kind;
    case "acting as another kind conflicts" acting_as_another_kind_conflicts;
    case "a commit by id" a_commit_by_id;
    case "a file at a commit" a_file_at_a_commit;
    case "lists come in pages" lists_come_in_pages;
    case "branches by name" branches_by_name;
    case "the keymap is served" the_keymap_is_served;
    case "the themes are served" the_themes_are_served;
    case "requesting a review" requesting_a_review;
    case "requesting for an agent" requesting_for_an_agent;
    case "requesting errors" requesting_errors;
    case "authors are listed" authors_are_listed;
  ]
