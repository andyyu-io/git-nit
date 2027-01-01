open Model
open Storage
open Types

(* The open review on a branch and the name of the base it compares with. *)
type reviewed = { review : Review_id.t option; base_name : string }

let reviewed cx ~default_base name =
  let review =
    Context.read cx @@ fun tx ->
    Option.bind (Store.Reviews.open_on_branch tx name) @@ fun rid ->
    Store.Reviews.find tx rid
  in
  match review with
  | Some (r : Store.Reviews.row) -> { review = Some r.id; base_name = r.base }
  | None -> { review = None; base_name = default_base }

let comparison base ({ ahead; behind; head = _ } : Git.distance) :
    branch_comparison =
  { base; ahead; behind }

let find_commit (commits : commit list) oid =
  match List.find_opt (fun (c : commit) -> Oid.equal c.oid oid) commits with
  | Some c -> c
  | None -> Format.kasprintf failwith "no commit %a among the heads" Oid.pp oid

let head_commits cx (heads : Git.branch_head list) =
  heads
  |> List.map (fun (h : Git.branch_head) -> h.head)
  |> List.sort_uniq Oid.compare
  |> Git.commits_at (Context.repo cx)

type compared = {
  branch : Git.branch_head;
  review : Review_id.t option;
  comparison : branch_comparison option;
}

(* The branches that compare with one base, compared with it. *)
let compare_with cx base_name branches =
  let repo = Context.repo cx in
  let compared (branch, { review; base_name = _ }) comparison =
    { branch; review; comparison }
  in
  match Git.base_heads repo base_name with
  | None -> List.map (fun branch -> compared branch None) branches
  | Some base ->
      branches
      |> List.map (fun ((h : Git.branch_head), _) -> h.head)
      |> Git.distances repo base
      |> List.map2
           (fun branch distance ->
             compared branch (Some (comparison base_name distance)))
           branches

let compare_all cx heads =
  let default_base = Repository.default_base cx in
  let branches =
    heads
    |> List.map (fun (h : Git.branch_head) ->
        (h, reviewed cx ~default_base h.name))
  in
  branches
  |> List.map (fun (_, { base_name; _ }) -> base_name)
  |> List.sort_uniq String.compare
  |> List.concat_map @@ fun base ->
     branches
     |> List.filter (fun (_, { base_name; _ }) -> String.equal base_name base)
     |> compare_with cx base

(* A branch with its place in the list. *)
type placed = {
  branch : Git.branch_head;
  commit : commit;
  place : Branch_cursor.t;
}

let place commits (branch : Git.branch_head) =
  let commit = find_commit commits branch.head in
  { branch; commit; place = { at = commit.authored_at; name = branch.name } }

let in_order : Direction.t -> Branch_cursor.t -> Branch_cursor.t -> int =
  function
  | Desc -> Branch_cursor.newest_first
  | Asc -> fun a b -> Branch_cursor.newest_first b a

let comparison_of compared (branch : Git.branch_head) =
  match
    compared
    |> List.find_opt (fun (c : compared) ->
        String.equal c.branch.name branch.name)
  with
  | Some c -> c
  | None -> Format.kasprintf failwith "branch %s isn't compared" branch.name

let list cx ?(direction = Direction.Desc) ?after ?limit () : branch_page =
  let in_order = in_order direction in
  let heads = Git.branches (Context.repo cx) in
  let commits = head_commits cx heads in
  let is_after { place; _ } =
    match after with Some cursor -> in_order place cursor > 0 | None -> true
  in
  let page =
    heads
    |> List.map (place commits)
    |> List.filter is_after
    |> List.sort (fun a b -> in_order a.place b.place)
    |> Paging.first limit
  in
  let compared =
    page.items |> List.map (fun { branch; _ } -> branch) |> compare_all cx
  in
  let view { branch; commit; place = _ } : branch =
    let ({ review; comparison; branch = _ } : compared) =
      comparison_of compared branch
    in
    { name = branch.name; head = commit; compared = comparison; review }
  in
  {
    branches = List.map view page.items;
    next = Option.map (fun { place; _ } -> place) page.last;
  }

let show cx name : branch_detail =
  let repo = Context.repo cx in
  let head =
    Git.resolve_branch repo name |> Error.or_fail (Branch_not_found name)
  in
  let { review; base_name } =
    reviewed cx ~default_base:(Repository.default_base cx) name
  in
  let base = Git.base_heads repo base_name in
  let open Concurrently in
  let+ commit = fun () -> Repository.commit cx head
  and+ distance =
   fun () -> Option.map (fun base -> Git.distance repo base head) base
  and+ commits =
   fun () -> Option.map (fun base -> Git.ahead repo base head) base
  in
  {
    name;
    head = commit;
    compared = Option.map (comparison base_name) distance;
    review;
    commits;
  }
