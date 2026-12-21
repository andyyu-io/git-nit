open Types

type role = As_author | As_reviewer

let role_of ~(review : Store.Reviews.row) actor =
  if Author.equal review.author.name actor then As_author else As_reviewer

let require_role role action ~review actor =
  match (role, role_of ~review actor) with
  | As_author, As_reviewer -> Error.fail (Author_only action)
  | As_reviewer, As_author -> Error.fail (Reviewer_only action)
  | As_author, As_author | As_reviewer, As_reviewer -> ()

let require_live (review : Store.Reviews.row) =
  match review.state with
  | `Closed -> Error.fail (Review_closed review.id)
  | `Open | `Approved -> ()

let allowed_from : thread_state -> thread_state list = function
  | `Addressed -> [ `Open ]
  | `Resolved -> [ `Open; `Addressed ]
  | `Open -> [ `Addressed; `Resolved ]

type transition = Allowed | Already_there | Not_allowed

let transition ~from ~to_ =
  if from = to_ then Already_there
  else if List.mem from (allowed_from to_) then Allowed
  else Not_allowed

let require_transition tn ~from ~to_ =
  match transition ~from ~to_ with
  | Allowed -> ()
  | Already_there | Not_allowed ->
      Error.fail (Invalid_thread_transition (tn, from, to_))

let transition_action : thread_state -> Error.action = function
  | `Addressed -> Address_thread
  | `Resolved -> Resolve_thread
  | `Open -> Reopen_thread

let transition_role : thread_state -> role = function
  | `Addressed -> As_author
  | `Resolved | `Open -> As_reviewer

let verdict_action : verdict -> Error.action option = function
  | `Comment -> None
  | `Approve -> Some Approve
  | `Request_changes -> Some Request_changes

let verdict_state : verdict -> review_state option = function
  | `Comment -> None
  | `Approve -> Some `Approved
  | `Request_changes -> Some `Open

let require_submittable rid ~entries ~body (verdict : verdict) =
  let has_drafts = entries > 0 in
  match (verdict, body) with
  | `Comment, None when not has_drafts -> Error.fail (Nothing_to_submit rid)
  | `Comment, (None | Some _) | `Approve, _ | `Request_changes, _ -> ()

let quote (range : Line_range.t) ~path lines =
  if range.first < 1 || range.last < range.first then
    Error.fail (Invalid_line_range range);
  let len = List.length lines in
  if range.last > len then Error.fail (Lines_out_of_range (path, range, len));
  lines
  |> List.filteri (fun i _ -> i + 1 >= range.first && i + 1 <= range.last)
  |> String.concat "\n"

let same_role a b =
  match (a, b) with
  | As_author, As_author | As_reviewer, As_reviewer -> true
  | As_author, As_reviewer | As_reviewer, As_author -> false

let verdicts ~(review : Store.Reviews.row) actor =
  match review.state with
  | `Closed -> []
  | `Open | `Approved ->
      let role = role_of ~review actor in
      List.filter
        (fun v ->
          match verdict_action v with
          | None -> true
          | Some _ -> same_role As_reviewer role)
        Verdict.all

let valid_review_transitions (review : Store.Reviews.row) : review_state list =
  match review.state with `Closed -> [] | `Open | `Approved -> [ `Closed ]

let valid_thread_transitions ~(review : Store.Reviews.row) actor ~from =
  match review.state with
  | `Closed -> []
  | `Open | `Approved ->
      let role = role_of ~review actor in
      List.filter
        (fun to_ ->
          same_role (transition_role to_) role
          &&
          match transition ~from ~to_ with
          | Allowed -> true
          | Already_there | Not_allowed -> false)
        Thread_state.all

let file_path (f : file_diff) =
  match (f.new_, f.old) with
  | Some v, _ | None, Some v -> v.path
  | None, None -> failwith "a file of a diff has an old or a new side"

let blob (v : file_version option) =
  Option.map (fun (v : file_version) -> v.blob) v

let mark (f : file_diff) ~viewed_at : Store.Viewed_files.row =
  {
    path = file_path f;
    old_blob = blob f.old;
    new_blob = blob f.new_;
    viewed_at;
  }

let same_blob a b = Option.equal Blob_id.equal a b

let viewed (marks : Store.Viewed_files.row list) files =
  List.filter_map
    (fun (f : file_diff) ->
      let path = file_path f in
      match
        List.find_opt
          (fun (m : Store.Viewed_files.row) -> String.equal m.path path)
          marks
      with
      | Some m
        when same_blob m.old_blob (blob f.old)
             && same_blob m.new_blob (blob f.new_) ->
          Some path
      | Some _ | None -> None)
    files
