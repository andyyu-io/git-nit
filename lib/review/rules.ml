open Model
open Storage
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
  | `Closed _ -> Error.fail (Review_closed review.id)
  | `Open | `Approved -> ()

let may_write (review : Store.Reviews.row) (actor : author) =
  match (review.pull_request, actor.kind) with
  | Some _, `Agent -> false
  | Some _, `Person | None, (`Agent | `Person) -> true

let require_may_write review actor =
  if not (may_write review actor) then
    Error.fail (Pull_request_person_only review.id)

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
  | Allowed | Already_there -> ()
  | Not_allowed -> Error.fail (Invalid_thread_transition (tn, from, to_))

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

let verdict_state : verdict -> Review_state.live option = function
  | `Comment -> None
  | `Approve -> Some `Approved
  | `Request_changes -> Some `Open

let require_submittable rid ~entries ~body (verdict : verdict) =
  let has_drafts = entries > 0 in
  match (verdict, body) with
  | `Comment, None when not has_drafts -> Error.fail (Nothing_to_submit rid)
  | `Comment, (None | Some _) | `Approve, _ | `Request_changes, _ -> ()

let quote (range : Line_range.t) ~path lines =
  if Line.compare range.last range.first < 0 then
    Error.fail (Invalid_line_range range);
  let len = Array.length lines in
  if Line.to_one_based range.last > len then
    Error.fail (Lines_out_of_range (path, range, len));
  let first = Line.to_index range.first and last = Line.to_index range.last in
  Array.sub lines first (last - first + 1)
  |> Array.to_list |> String.concat "\n"

let same_role a b =
  match (a, b) with
  | As_author, As_author | As_reviewer, As_reviewer -> true
  | As_author, As_reviewer | As_reviewer, As_author -> false

let verdicts ~(review : Store.Reviews.row) actor =
  match review.state with
  | `Closed _ -> []
  | `Open | `Approved -> (
      let role = role_of ~review actor in
      Verdict.all
      |> List.filter @@ fun v ->
         match verdict_action v with
         | None -> true
         | Some _ -> same_role As_reviewer role)

let valid_review_transitions (review : Store.Reviews.row) :
    Review_state_kind.t list =
  match review.state with `Closed _ -> [] | `Open | `Approved -> [ `Closed ]

let valid_thread_transitions ~(review : Store.Reviews.row) actor ~from =
  match review.state with
  | `Closed _ -> []
  | `Open | `Approved -> (
      let role = role_of ~review actor in
      Thread_state.all
      |> List.filter @@ fun to_ ->
         same_role (transition_role to_) role
         &&
         match transition ~from ~to_ with
         | Allowed -> true
         | Already_there | Not_allowed -> false)
