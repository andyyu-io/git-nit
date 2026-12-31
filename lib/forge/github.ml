open Model
open Types
open Yojson.Safe.Util

let head_ref n = Format.asprintf "refs/pull/%d/head" n

(* Asking *)

let thread_comments =
  {|
    pageInfo { hasNextPage endCursor }
    nodes {
      fullDatabaseId
      viewerDidAuthor
      author { login __typename }
      body
      createdAt
      diffHunk
      originalCommit { oid }
      pullRequestReview { id state }
    }
  |}

(* One page of each list. A list that has ended gives an empty page after its
   last cursor. *)
let pull_request_query =
  Format.asprintf
    {|
      query($owner: String!, $name: String!, $number: Int!,
            $reviewThreads: String, $reviews: String, $comments: String) {
        repository(owner: $owner, name: $name) {
          pullRequest(number: $number) {
            url
            number
            createdAt
            closedAt
            baseRepository { nameWithOwner }
            title
            body
            state
            viewerDidAuthor
            author { login __typename }
            baseRefName
            baseRefOid
            headRefOid
            reviewDecision
            timelineItems(last: 1, itemTypes: [CLOSED_EVENT]) {
              nodes {
                ... on ClosedEvent {
                  actor { login __typename }
                  createdAt
                }
              }
            }
            reviewThreads(first: 100, after: $reviewThreads) {
              pageInfo { hasNextPage endCursor }
              nodes {
                id
                isResolved
                viewerCanResolve
                viewerCanUnresolve
                path
                diffSide
                startDiffSide
                originalLine
                originalStartLine
                comments(first: 100) { %s }
              }
            }
            reviews(first: 100, after: $reviews) {
              pageInfo { hasNextPage endCursor }
              nodes {
                id
                viewerDidAuthor
                author { login __typename }
                body
                state
                submittedAt
                commit { oid }
              }
            }
            comments(first: 100, after: $comments) {
              pageInfo { hasNextPage endCursor }
              nodes {
                fullDatabaseId
                viewerDidAuthor
                author { login __typename }
                body
                createdAt
              }
            }
          }
        }
      }
    |}
    thread_comments

let thread_query =
  Format.asprintf
    {|
      query($thread: ID!, $comments: String) {
        node(id: $thread) {
          ... on PullRequestReviewThread {
            comments(first: 100, after: $comments) { %s }
          }
        }
      }
    |}
    thread_comments

let format =
  Format.asprintf "%s%s" pull_request_query thread_query
  |> Digest.string |> Digest.to_hex

let ask proc ~dir ?stdin arguments =
  let command = [ "gh"; "api"; "graphql" ] in
  Provider.run_in proc ~dir ~shown:command ?stdin (command @ arguments)
  |> Yojson.Safe.from_string |> member "data"

let graphql proc ~dir query variables =
  ask proc ~dir ("-f" :: Format.asprintf "query=%s" query :: variables)

(* [gh] puts in the repository that [dir] is a clone of. *)
let pull_request_variables n =
  [
    "-F";
    "owner={owner}";
    "-F";
    "name={repo}";
    "-F";
    Format.asprintf "number=%d" n;
  ]

let nodes json = json |> member "nodes" |> to_list

let next_cursor json =
  let page = member "pageInfo" json in
  if page |> member "hasNextPage" |> to_bool then
    Some (page |> member "endCursor" |> to_string)
  else None

let cursor_variable name = function
  | Some cursor -> [ "-f"; Format.asprintf "%s=%s" name cursor ]
  | None -> []

(* A field of an object, replaced. *)
let with_field name value json =
  `Assoc
    (to_assoc json
    |> List.map (fun (key, old) ->
        (key, if String.equal key name then value else old)))

let rec rest_of_comments proc ~dir thread cursor =
  let page =
    graphql proc ~dir thread_query
      ([ "-f"; Format.asprintf "thread=%s" thread ]
      @ cursor_variable "comments" (Some cursor))
    |> member "node" |> member "comments"
  in
  nodes page
  @
  match next_cursor page with
  | Some cursor -> rest_of_comments proc ~dir thread cursor
  | None -> []

let with_all_comments proc ~dir thread =
  let page = member "comments" thread in
  let rest =
    match next_cursor page with
    | Some cursor ->
        rest_of_comments proc ~dir (thread |> member "id" |> to_string) cursor
    | None -> []
  in
  with_field "comments" (`List (nodes page @ rest)) thread

let lists = [ "reviewThreads"; "reviews"; "comments" ]

(* The pull request with every page of each list, as plain lists. [cursors] is
   where each list has been read to. *)
let rec all_pages proc ~dir n cursors =
  let pull_request =
    graphql proc ~dir pull_request_query
      (pull_request_variables n
      @ List.concat_map
          (fun (name, cursor) -> cursor_variable name cursor)
          cursors)
    |> member "repository" |> member "pullRequest"
  in
  let page name = member name pull_request in
  let rest =
    if List.exists (fun name -> next_cursor (page name) <> None) lists then
      let read_to name =
        match page name |> member "pageInfo" |> member "endCursor" with
        | `String cursor -> Some cursor
        | _ -> List.assoc name cursors
      in
      Some
        (lists
        |> List.map (fun name -> (name, read_to name))
        |> all_pages proc ~dir n)
    else None
  in
  lists
  |> List.fold ~init:pull_request @@ fun json name ->
     let later =
       match rest with
       | Some rest -> rest |> member name |> to_list
       | None -> []
     in
     with_field name (`List (nodes (page name) @ later)) json

let fetch proc ~dir n =
  let json =
    all_pages proc ~dir n (List.map (fun name -> (name, None)) lists)
  in
  let threads =
    json |> member "reviewThreads" |> to_list
    |> List.map (with_all_comments proc ~dir)
  in
  with_field "reviewThreads" (`List threads) json

(* Reading *)

let text name json = json |> member name |> to_string
let time name json = text name json |> Time.of_string
let oid json = text "oid" json |> Oid.of_string

(* GitHub shows a deleted account's work as by [ghost]. *)
let author_of json : author =
  match json with
  | `Null -> { name = Author.of_string "ghost"; kind = `Person }
  | json ->
      {
        name = Author.of_string (text "login" json);
        kind =
          (match text "__typename" json with "Bot" -> `Agent | _ -> `Person);
      }

let author json = json |> member "author" |> author_of

let pull_request_state json : pull_request_state =
  match text "state" json with
  | "OPEN" -> `Open
  | "MERGED" -> `Merged
  | "CLOSED" -> `Closed
  | state ->
      Format.kasprintf failwith "GitHub gave a pull request the state %s" state

let details json : Provider.details =
  let state = pull_request_state json in
  {
    pull_request =
      {
        forge = `Github;
        url = text "url" json;
        number = json |> member "number" |> to_int;
        state;
        created_at = time "createdAt" json;
      };
    repository =
      member "baseRepository" json
      |> text "nameWithOwner" |> Repository_path.of_string;
    title = text "title" json;
    body = text "body" json;
    author = author json;
    base = text "baseRefName" json;
    ended_onto =
      (match state with
      | `Merged | `Closed -> Some (text "baseRefOid" json |> Oid.of_string)
      | `Open -> None);
    head = text "headRefOid" json |> Oid.of_string;
  }

let written = function "" -> None | body -> Some body

(* The id of the review we give a comment that GitHub has in none. *)
let lone_id json = text "fullDatabaseId" json |> Forge_review_id.of_string

let comment_id json =
  text "fullDatabaseId" json |> int_of_string |> Comment_id.of_int

let thread_comment json : Provider.comment =
  {
    id = comment_id json;
    author = author json;
    body = text "body" json;
    created_at = time "createdAt" json;
    review =
      (match member "pullRequestReview" json with
      | `Null -> lone_id json
      | review -> text "id" review |> Forge_review_id.of_string);
  }

(* Whether a comment is in a review its author hasn't submitted, which GitHub
   shows only to them. *)
let is_pending json =
  match member "pullRequestReview" json with
  | `Null -> false
  | review -> String.equal (text "state" review) "PENDING"

let line n =
  match Line.of_one_based n with
  | Some line -> line
  | None -> Format.kasprintf failwith "GitHub gave the line %d" n

(* The last [count] lines of a side of a hunk, which ends where its thread
   does. *)
let quoted_from hunk ~(side : Side.t) ~count =
  let other = match side with `Old -> '+' | `New -> '-' in
  let on_side =
    String.split_on_char '\n' hunk
    |> List.filter @@ fun line ->
       not
         (String.starts_with ~prefix:"@@" line
         || String.starts_with ~prefix:"\\" line
         || (line <> "" && line.[0] = other))
  in
  let text line =
    if line = "" then "" else String.sub line 1 (String.length line - 1)
  in
  on_side |> List.rev
  |> List.filteri (fun i _ -> i < count)
  |> List.rev_map text |> String.concat "\n"

(* What a thread is on: lines, or a file as a whole, which has none. One that
   starts on the other side of the diff is taken to be on its last line. *)
let lines_of json : Line_range.t option =
  match member "originalLine" json |> to_int_option with
  | None -> None
  | Some last ->
      let is_across =
        match member "startDiffSide" json |> to_string_option with
        | Some start -> not (String.equal start (text "diffSide" json))
        | None -> false
      in
      let first =
        match member "originalStartLine" json |> to_int_option with
        | Some first when not is_across -> first
        | Some _ | None -> last
      in
      Some { first = line first; last = line last }

let published_comments json =
  json |> member "comments" |> to_list
  |> List.filter (fun comment -> not (is_pending comment))

let thread json : Provider.thread option =
  match (lines_of json, published_comments json) with
  | None, _ | _, [] -> None
  | Some lines, (first :: replies : Yojson.Safe.t list) -> (
      match member "originalCommit" first with
      | `Null -> None
      | commit ->
          let side : Side.t =
            match text "diffSide" json with
            | "LEFT" -> `Old
            | "RIGHT" -> `New
            | side ->
                Format.kasprintf failwith "GitHub gave a thread the side %s"
                  side
          in
          let count =
            Line.to_one_based lines.last - Line.to_one_based lines.first + 1
          in
          let is_resolved = json |> member "isResolved" |> to_bool in
          Some
            {
              id = text "id" json |> Forge_thread_id.of_string;
              commit = oid commit;
              path = text "path" json |> Path.of_string;
              side;
              lines;
              quoted = quoted_from (text "diffHunk" first) ~side ~count;
              is_resolved;
              can_change =
                json
                |> member
                     (if is_resolved then "viewerCanUnresolve"
                      else "viewerCanResolve")
                |> to_bool;
              first = thread_comment first;
              replies = List.map thread_comment replies;
            })

let whole_comment ?about json : Provider.whole_comment =
  let body = text "body" json in
  {
    id = comment_id json;
    author = author json;
    body =
      (match about with
      | Some path -> Format.asprintf "On %a:\n\n%s" Code.string path body
      | None -> body);
    created_at = time "createdAt" json;
  }

(* The comments of a thread that {!thread} can't place on lines. *)
let whole_comments_of_thread json =
  match thread json with
  | Some _ -> []
  | None ->
      published_comments json
      |> List.map (whole_comment ~about:(text "path" json))

(* The reviews of a thread's comments that GitHub has in none. *)
let lone_reviews json : Provider.review list =
  match thread json with
  | None -> []
  | Some { commit; _ } -> (
      published_comments json
      |> List.filter (fun comment -> member "pullRequestReview" comment = `Null)
      |> List.map @@ fun comment : Provider.review ->
         {
           id = lone_id comment;
           author = author comment;
           verdict = Given `Comment;
           body = None;
           commit = Some commit;
           is_viewers = comment |> member "viewerDidAuthor" |> to_bool;
           submitted_at = time "createdAt" comment;
         })

let review json : Provider.review option =
  let given verdict : Provider.review option =
    Some
      {
        id = text "id" json |> Forge_review_id.of_string;
        author = author json;
        verdict;
        body = written (text "body" json);
        commit =
          (match member "commit" json with
          | `Null -> None
          | commit -> Some (oid commit));
        is_viewers = json |> member "viewerDidAuthor" |> to_bool;
        submitted_at = time "submittedAt" json;
      }
  in
  match text "state" json with
  | "PENDING" -> None
  | "COMMENTED" -> given (Given `Comment)
  | "APPROVED" -> given (Given `Approve)
  | "CHANGES_REQUESTED" -> given (Given `Request_changes)
  | "DISMISSED" -> given Dismissed
  | state -> Format.kasprintf failwith "GitHub gave a review the state %s" state

(* Whether each reviewer's latest verdict approves, and there is one. GitHub
   decides only where the base branch requires reviews. *)
let is_approved json (reviews : Provider.review list) =
  match member "reviewDecision" json with
  | `String decision -> String.equal decision "APPROVED"
  | _ -> (
      let latest =
        reviews
        |> List.fold ~init:[] @@ fun latest (r : Provider.review) ->
           match r.verdict with
           | Given ((`Approve | `Request_changes) as verdict) ->
               (r.author.name, verdict)
               :: List.remove_assoc r.author.name latest
           | Given `Comment | Dismissed -> latest
      in
      match latest with
      | [] -> false
      | _ :: _ -> List.for_all (fun (_, verdict) -> verdict = `Approve) latest)

(* GitHub has no event for some, such as those of a deleted fork. *)
let closure json : closure =
  match json |> member "timelineItems" |> nodes with
  | event :: _ ->
      { by = member "actor" event |> author_of; at = time "createdAt" event }
  | [] -> { by = author_of `Null; at = time "closedAt" json }

let state json reviews : Review_state.t =
  match pull_request_state json with
  | `Open -> if is_approved json reviews then `Approved else `Open
  | `Merged | `Closed -> `Closed (closure json)

let by_time time = List.stable_sort (fun a b -> Time.compare (time a) (time b))

let contents json : Provider.contents =
  let list name = json |> member name |> to_list in
  let reviews = list "reviews" |> List.filter_map review in
  let lone = list "reviewThreads" |> List.concat_map lone_reviews in
  let comments =
    List.map (fun json -> whole_comment json) (list "comments")
    @ List.concat_map whole_comments_of_thread (list "reviewThreads")
  in
  {
    details = details json;
    state = state json reviews;
    verdicts =
      (if json |> member "viewerDidAuthor" |> to_bool then [ `Comment ]
       else Verdict.all);
    reviews =
      reviews @ lone |> by_time (fun (r : Provider.review) -> r.submitted_at);
    comments =
      comments |> by_time (fun (c : Provider.whole_comment) -> c.created_at);
    threads =
      list "reviewThreads" |> List.filter_map thread
      |> by_time (fun (t : Provider.thread) -> t.first.created_at);
  }

(* Publishing *)

let commentable : Provider.commentable = Shown { context = 3 }

let mutate proc ~dir query input =
  let request =
    `Assoc
      [
        ("query", `String query);
        ("variables", `Assoc [ ("input", `Assoc input) ]);
      ]
  in
  ask proc ~dir ~stdin:(Yojson.Safe.to_string request) [ "--input"; "-" ]

(* GitHub shows a pending review only to its author. *)
let own_draft_query =
  {|
    query($owner: String!, $name: String!, $number: Int!, $comments: String) {
      repository(owner: $owner, name: $name) {
        pullRequest(number: $number) {
          id
          reviews(first: 1, states: [PENDING]) {
            nodes {
              id
              url
              body
              comments(first: 100, after: $comments) {
                pageInfo { hasNextPage endCursor }
                nodes { body }
              }
            }
          }
        }
      }
    }
  |}

let ask_own_draft proc ~dir n cursor =
  graphql proc ~dir own_draft_query
    (pull_request_variables n @ cursor_variable "comments" cursor)
  |> member "repository" |> member "pullRequest"

let rec own_draft_from proc ~dir n cursor : Provider.own_draft option =
  match ask_own_draft proc ~dir n cursor |> member "reviews" |> nodes with
  | [] -> None
  | json :: _ ->
      let page = member "comments" json in
      let rest =
        match next_cursor page with
        | Some _ as cursor -> own_draft_from proc ~dir n cursor
        | None -> None
      in
      Some
        {
          id = text "id" json |> Forge_review_id.of_string;
          url = text "url" json;
          note = written (text "body" json);
          comments =
            List.map (text "body") (nodes page)
            @ Option.fold rest ~none:[] ~some:(fun (d : Provider.own_draft) ->
                d.comments);
        }

let own_draft proc ~dir n = own_draft_from proc ~dir n None

let new_thread (t : Provider.new_thread) =
  let side = match t.side with `Old -> "LEFT" | `New -> "RIGHT" in
  let line n = `Int (Line.to_one_based n) in
  let start =
    if Line.equal t.lines.first t.lines.last then []
    else [ ("startLine", line t.lines.first); ("startSide", `String side) ]
  in
  `Assoc
    ([
       ("path", `String (Path.to_string t.path));
       ("side", `String side);
       ("line", line t.lines.last);
       ("body", `String t.body);
     ]
    @ start)

let start_draft proc ~dir n ~head threads =
  let pull_request = ask_own_draft proc ~dir n None |> text "id" in
  mutate proc ~dir
    {|
      mutation($input: AddPullRequestReviewInput!) {
        addPullRequestReview(input: $input) { pullRequestReview { id } }
      }
    |}
    [
      ("pullRequestId", `String pull_request);
      ("commitOID", `String (Oid.to_string head));
      ("threads", `List (List.map new_thread threads));
    ]
  |> member "addPullRequestReview"
  |> member "pullRequestReview" |> text "id" |> Forge_review_id.of_string

let draft_reply proc ~dir _n ~draft ~thread body =
  ignore
    (mutate proc ~dir
       {|
         mutation($input: AddPullRequestReviewThreadReplyInput!) {
           addPullRequestReviewThreadReply(input: $input) { comment { id } }
         }
       |}
       [
         ("pullRequestReviewId", `String (Forge_review_id.to_string draft));
         ( "pullRequestReviewThreadId",
           `String (Forge_thread_id.to_string thread) );
         ("body", `String body);
       ])

let discard_draft proc ~dir _n draft =
  ignore
    (mutate proc ~dir
       {|
         mutation($input: DeletePullRequestReviewInput!) {
           deletePullRequestReview(input: $input) { pullRequestReview { id } }
         }
       |}
       [ ("pullRequestReviewId", `String (Forge_review_id.to_string draft)) ])

let event : Verdict.t -> string = function
  | `Comment -> "COMMENT"
  | `Approve -> "APPROVE"
  | `Request_changes -> "REQUEST_CHANGES"

let publish_draft proc ~dir _n draft verdict ~body =
  let body =
    body |> Option.map (fun body -> ("body", `String body)) |> Option.to_list
  in
  ignore
    (mutate proc ~dir
       {|
         mutation($input: SubmitPullRequestReviewInput!) {
           submitPullRequestReview(input: $input) { pullRequestReview { id } }
         }
       |}
       (("pullRequestReviewId", `String (Forge_review_id.to_string draft))
       :: ("event", `String (event verdict))
       :: body))

let pull_request_id_query =
  {|
    query($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        pullRequest(number: $number) { id }
      }
    }
  |}

let post_comment proc ~dir n body =
  let pull_request =
    graphql proc ~dir pull_request_id_query (pull_request_variables n)
    |> member "repository" |> member "pullRequest" |> text "id"
  in
  mutate proc ~dir
    {|
      mutation($input: AddCommentInput!) {
        addComment(input: $input) { commentEdge { node { fullDatabaseId } } }
      }
    |}
    [ ("subjectId", `String pull_request); ("body", `String body) ]
  |> member "addComment" |> member "commentEdge" |> member "node" |> comment_id

let resolve proc ~dir _n thread (resolution : Provider.resolution) =
  let query =
    match resolution with
    | Resolve ->
        {|
        mutation($input: ResolveReviewThreadInput!) {
          resolveReviewThread(input: $input) { thread { id } }
        }
      |}
    | Reopen ->
        {|
        mutation($input: UnresolveReviewThreadInput!) {
          unresolveReviewThread(input: $input) { thread { id } }
        }
      |}
  in
  ignore
    (mutate proc ~dir query
       [ ("threadId", `String (Forge_thread_id.to_string thread)) ])
