open Model
open Storage
open Types

(* A branch's base and where the base branch points, if it exists. *)
type base = { name : string; heads : Git.base_heads option }

(* The live review on a branch and the base it compares with. *)
let review_and_base session name =
  let review =
    Store.read (Context.store session) (fun tx ->
        Option.bind (Store.Reviews.live_on_branch tx name) @@ fun rid ->
        Store.Reviews.find tx rid)
  in
  let base =
    match review with
    | Some (r : Store.Reviews.row) -> r.base
    | None -> Repository.default_base
  in
  ( Option.map (fun (r : Store.Reviews.row) -> r.id) review,
    { name = base; heads = Git.base_heads (Context.repo session) base } )

let comparison session base (head : Oid.t) : branch_comparison option =
  Option.map
    (fun heads ->
      {
        base = base.name;
        ahead = Git.count_ahead (Context.repo session) heads head;
        behind = Git.count_behind (Context.repo session) heads head;
      })
    base.heads

let find_commit (commits : commit list) oid =
  match List.find_opt (fun (c : commit) -> Oid.equal c.oid oid) commits with
  | Some c -> c
  | None -> Format.kasprintf failwith "no commit %a among the heads" Oid.pp oid

let newest_first (a : branch) (b : branch) =
  match Time.compare b.head.authored_at a.head.authored_at with
  | 0 -> String.compare a.name b.name
  | n -> n

let list session =
  let heads = Git.branches (Context.repo session) in
  let commits =
    Git.commits_at (Context.repo session)
      (List.sort_uniq
         (fun a b -> String.compare (Oid.to_string a) (Oid.to_string b))
         (List.map (fun (h : Git.branch_head) -> h.head) heads))
  in
  List.sort newest_first
    (List.map
       (fun (h : Git.branch_head) : branch ->
         let review, base = review_and_base session h.name in
         {
           name = h.name;
           head = find_commit commits h.head;
           compared = comparison session base h.head;
           review;
         })
       heads)

let show session name : branch_detail =
  let head =
    match Git.resolve_branch (Context.repo session) name with
    | Some h -> h
    | None -> Error.fail (Branch_not_found name)
  in
  let review, base = review_and_base session name in
  {
    name;
    head = Repository.commit session head;
    compared = comparison session base head;
    review;
    commits =
      Option.map
        (fun heads -> Git.ahead (Context.repo session) heads head)
        base.heads;
  }
