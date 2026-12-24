open Model
open Storage
open Types

(* The live review on a branch and the name of the base it compares with. *)
type reviewed = { review : Review_id.t option; base_name : string }

let reviewed session name =
  let review =
    Store.read (Context.store session) (fun tx ->
        Option.bind (Store.Reviews.live_on_branch tx name) @@ fun rid ->
        Store.Reviews.find tx rid)
  in
  match review with
  | Some (r : Store.Reviews.row) -> { review = Some r.id; base_name = r.base }
  | None -> { review = None; base_name = Repository.default_base }

let comparison base ({ ahead; behind; head = _ } : Git.distance) :
    branch_comparison =
  { base; ahead; behind }

let find_commit (commits : commit list) oid =
  match List.find_opt (fun (c : commit) -> Oid.equal c.oid oid) commits with
  | Some c -> c
  | None -> Format.kasprintf failwith "no commit %a among the heads" Oid.pp oid

let newest_first (a : branch) (b : branch) =
  match Time.compare b.head.authored_at a.head.authored_at with
  | 0 -> String.compare a.name b.name
  | n -> n

let head_commits session (heads : Git.branch_head list) =
  heads
  |> List.map (fun (h : Git.branch_head) -> h.head)
  |> List.sort_uniq (fun a b ->
      String.compare (Oid.to_string a) (Oid.to_string b))
  |> Git.commits_at (Context.repo session)

type compared = {
  branch : Git.branch_head;
  review : Review_id.t option;
  comparison : branch_comparison option;
}

(* The branches that compare with one base, compared with it. *)
let compare_with session base_name branches =
  let repo = Context.repo session in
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

let compare_all session heads =
  let branches =
    List.map (fun (h : Git.branch_head) -> (h, reviewed session h.name)) heads
  in
  branches
  |> List.map (fun (_, { base_name; _ }) -> base_name)
  |> List.sort_uniq String.compare
  |> List.concat_map (fun base ->
      branches
      |> List.filter (fun (_, { base_name; _ }) -> String.equal base_name base)
      |> compare_with session base)

let list session =
  let heads = Git.branches (Context.repo session) in
  let commits, compared =
    Eio.Fiber.pair
      (fun () -> head_commits session heads)
      (fun () -> compare_all session heads)
  in
  compared
  |> List.map (fun { branch; review; comparison } : branch ->
      {
        name = branch.name;
        head = find_commit commits branch.head;
        compared = comparison;
        review;
      })
  |> List.sort newest_first

let show session name : branch_detail =
  let repo = Context.repo session in
  let head =
    match Git.resolve_branch repo name with
    | Some h -> h
    | None -> Error.fail (Branch_not_found name)
  in
  let { review; base_name } = reviewed session name in
  let base = Git.base_heads repo base_name in
  let commit, (distance, commits) =
    Eio.Fiber.pair
      (fun () -> Repository.commit session head)
      (fun () ->
        Eio.Fiber.pair
          (fun () -> Option.map (fun base -> Git.distance repo base head) base)
          (fun () -> Option.map (fun base -> Git.ahead repo base head) base))
  in
  {
    name;
    head = commit;
    compared = Option.map (comparison base_name) distance;
    review;
    commits;
  }
