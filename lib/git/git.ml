open Model
open Types

module Log =
  (val Logging.source "git-nit.git" ~doc:"The git commands that are run")

let args_field =
  Logging.field "args" ~doc:"What git was asked." @@ fun args ->
  `List (List.map (fun arg -> `String arg) args)

let code_field =
  Logging.field "exit_code" ~doc:"Git's exit code, null if a signal ended it."
  @@ function
  | Some code -> `Int code
  | None -> `Null

type proc = Coprocess.proc

type repo = {
  proc : proc;
  root : Path.t;
  common_dir : Path.t;
  objects : Objects.t;
  attribute_reader : Attribute_reader.t;
}

let root r = r.root
let common_dir r = r.common_dir

let run ?stdin proc dir args =
  let elapsed = Logging.stopwatch () in
  let o =
    Command.run ?stdin proc ("git" :: "-C" :: Path.to_string dir :: args)
  in
  Log.debug (fun m ->
      m "ran git"
        [ args_field args; code_field o.code; Logging.duration (elapsed ()) ]);
  o

let failed args (o : Command.output) = Error.fail (Git_failed (args, o.err))

let ok ?stdin proc dir args =
  let o = run ?stdin proc dir args in
  match o.code with Some 0 -> o.out | _ -> failed args o

(* What git prints when run in the repository, which must succeed. *)
let git ?stdin repo args = ok ?stdin repo.proc repo.root args

(* The same, or [None] if git exits with 1. Git gives that code no general
   meaning, so this is only for commands that exit with 1 to say there is no such
   thing: [config --get] and [--get-regexp], [rev-parse --verify -q],
   [merge-base] and [symbolic-ref -q]. With any other command it would hide a
   failure as [None]. *)
let git_opt repo args =
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> Some o.out
  | Some 1 -> None
  | Some _ | None -> failed args o

let discover ~sw proc dir =
  let path args =
    ok proc dir ("rev-parse" :: args) |> String.trim |> Path.of_string
  in
  let common_dir = path [ "--path-format=absolute"; "--git-common-dir" ] in
  {
    proc;
    root = path [ "--show-toplevel" ];
    common_dir;
    objects = Objects.make ~sw proc ~git_dir:common_dir;
    attribute_reader = Attribute_reader.make ~sw proc ~git_dir:common_dir;
  }

type config_source = Config | File of Path.t | Blob of Blob_id.t

let config_value ?(source = Config) repo name =
  let from =
    match source with
    | Config -> []
    | File path -> [ "--file"; Path.to_string path ]
    | Blob blob -> [ "--blob"; Blob_id.to_string blob ]
  in
  git_opt repo (("config" :: from) @ [ "--get"; name ])
  |> Option.map String.trim

let set_local_config repo name value =
  ignore (git repo [ "config"; "--local"; name; value ])

let user_name repo = config_value repo "user.name"

type config_entry = { name : string; value : string option }

(* One entry of [git config -z]: the name, then a newline and the value if it
   has one. *)
let config_entry ~prefix text =
  let full, value =
    match String.index_opt text '\n' with
    | Some i ->
        ( String.sub text 0 i,
          Some (String.sub text (i + 1) (String.length text - i - 1)) )
    | None -> (text, None)
  in
  match String.strip_prefix ~prefix full with
  | Some name -> { name; value }
  | None ->
      Format.kasprintf failwith "git config listed %s, outside %s" full prefix

let config_section repo section =
  let prefix = Format.asprintf "%s." section in
  let pattern =
    String.split_on_char '.' prefix
    |> String.concat "\\." |> Format.asprintf "^%s"
  in
  match git_opt repo [ "config"; "-z"; "--get-regexp"; pattern ] with
  | Some out ->
      String.split_on_char '\000' out
      |> List.filter_map (function
        | "" -> None
        | e -> Some (config_entry ~prefix e))
  | None -> []

let current_branch repo =
  git_opt repo [ "symbolic-ref"; "--short"; "-q"; "HEAD" ]
  |> Error.or_fail Detached_head
  |> String.trim

let default_branch repo =
  Option.bind
    (git_opt repo [ "symbolic-ref"; "-q"; "refs/remotes/origin/HEAD" ])
  @@ fun ref ->
  String.trim ref |> String.strip_prefix ~prefix:"refs/remotes/origin/"

let resolve_ref repo ref =
  git_opt repo
    [ "rev-parse"; "--verify"; "-q"; Format.asprintf "%s^{commit}" ref ]
  |> Option.map (fun out -> String.trim out |> Oid.of_string)

let branch_ref branch = Format.asprintf "refs/heads/%s" branch
let remote_ref branch = Format.asprintf "refs/remotes/%s" branch
let resolve_branch repo branch = resolve_ref repo (branch_ref branch)

type base_heads = { local : Oid.t; upstream : Oid.t option; tip : Oid.t option }

(* The heads of a branch at [local] that is [track] its upstream, as git's
   [%(upstream:trackshort)] prints it: nothing without an upstream. *)
let tracked repo ~local ~upstream_ref ~track =
  match track with
  | "" -> { local; upstream = None; tip = Some local }
  | "=" -> { local; upstream = Some local; tip = Some local }
  | ">" -> { local; upstream = resolve_ref repo upstream_ref; tip = Some local }
  | "<" ->
      let upstream = resolve_ref repo upstream_ref in
      { local; upstream; tip = upstream }
  | "<>" -> { local; upstream = resolve_ref repo upstream_ref; tip = None }
  | _ -> Format.kasprintf failwith "Git.base_heads: a branch tracks as %S" track

let base_heads repo branch =
  git repo
    [
      "for-each-ref";
      "--format=%(refname) %(objectname) %(upstream) %(upstream:trackshort)";
      branch_ref branch;
      remote_ref branch;
    ]
  |> String.lines
  |> List.find_map @@ fun line ->
     match String.split_on_char ' ' line with
     | [ ref; local; upstream_ref; track ] ->
         (* The pattern also lists the branches under [branch/]. *)
         if List.mem ref [ branch_ref branch; remote_ref branch ] then
           Some (tracked repo ~local:(Oid.of_string local) ~upstream_ref ~track)
         else None
     | _ -> Format.kasprintf failwith "Git.base_heads: a line %S" line

let base_revs { local; upstream; tip = _ } =
  List.map Oid.to_string (local :: Option.to_list upstream)

let common_ancestor repo ~base (head : Oid.t) revs =
  git_opt repo ("merge-base" :: Oid.to_string head :: revs)
  |> Error.or_fail (No_merge_base (base, head))
  |> String.trim |> Oid.of_string

let merge_base repo ~base head =
  base_heads repo base
  |> Error.or_fail (Branch_not_found base)
  |> base_revs
  |> common_ancestor repo ~base head

let head repo =
  git repo [ "rev-parse"; "--verify"; "HEAD^{commit}" ]
  |> String.trim |> Oid.of_string

let has_changes repo =
  git repo
    [ "--no-optional-locks"; "status"; "--porcelain"; "--untracked-files=no" ]
  |> String.equal "" |> not

let tracked_files repo =
  git repo [ "ls-files"; "-z" ]
  |> String.split_on_char '\000'
  |> List.filter_map @@ function
     | "" -> None
     | path -> Some (Path.of_string path)

(* What [.gitattributes] says of paths, as committed in [oid]. Git also reads
   the attributes files that aren't committed: [info/attributes] and
   [core.attributesFile]. *)
let attributes repo (oid : Oid.t) paths =
  let stdin =
    paths
    |> List.map (fun path -> Format.asprintf "%s\000" (Path.to_string path))
    |> String.concat ""
  in
  git ~stdin repo (Attributes.command oid) |> Attributes.parse

let listed_file repo oid path =
  Option.bind (Objects.entry repo.objects oid path)
  @@ fun ({ mode; id } : Objects.entry) ->
  match mode with
  | "40000" -> None
  | mode -> File_version.parse ~mode ~blob:id path

let blob_at repo oid path =
  listed_file repo oid path
  |> Option.map @@ fun (file : file_version) -> file.blob

let file repo oid path =
  listed_file repo oid path
  |> Option.map @@ fun (file : file_version) ->
     let { language; generated = _ } : Attributes.t =
       Attribute_reader.read repo.attribute_reader oid path
     in
     { file with language }

let blob repo id = Objects.blob repo.objects id

let file_lines repo oid path =
  Option.bind (listed_file repo oid path) (fun (file : file_version) ->
      blob repo file.blob)
  |> Option.map @@ fun text -> String.lines text |> Array.of_list

let commit_exists repo oid = Objects.commit_exists repo.objects oid

(* Commits *)

let rec drop_trailing_newlines s =
  let n = String.length s in
  if n > 0 && s.[n - 1] = '\n' then
    drop_trailing_newlines (String.sub s 0 (n - 1))
  else s

(* Each commit is six NUL-terminated fields; git ends each record with a
   newline, which starts the next one's first field. *)
let commit_format = "%H%x00%P%x00%an%x00%aI%x00%s%x00%b%x00"

let rec parse_commits = function
  | oid :: parents :: author :: authored_at :: subject :: body :: rest ->
      {
        oid = Oid.of_string (String.trim oid);
        parents =
          String.split_on_char ' ' parents
          |> List.filter (fun p -> p <> "")
          |> List.map Oid.of_string;
        author;
        authored_at = Time.of_string authored_at;
        subject;
        body = drop_trailing_newlines body;
      }
      :: parse_commits rest
  | [] | [ _ ] -> []
  | _ :: _ :: _ -> failwith "Git.commits: a record with fewer than six fields"

let log repo args =
  git repo
    ([
       "log";
       "--no-color";
       "--no-show-signature";
       Format.asprintf "--format=%s" commit_format;
     ]
    @ args @ [ "--" ])
  |> String.split_on_char '\000'
  |> parse_commits

let commits repo ~from ~to_ =
  log repo [ "--reverse"; Format.asprintf "%a..%a" Oid.pp from Oid.pp to_ ]

let ahead_revs heads head = Oid.to_string head :: "--not" :: base_revs heads
let ahead repo heads head = log repo ("--reverse" :: ahead_revs heads head)

let commits_at repo oids =
  match oids with
  | [] -> []
  | _ :: _ -> log repo ("--no-walk=unsorted" :: List.map Oid.to_string oids)

let commit repo oid =
  if commit_exists repo oid then
    match log repo [ "-1"; Oid.to_string oid ] with
    | [ c ] -> Some c
    | cs ->
        Format.kasprintf failwith "Git.commit: %d commits for %a"
          (List.length cs) Oid.pp oid
  else None

type branch_head = { name : string; head : Oid.t }

let heads_prefix = "refs/heads/"

let branch_head line =
  let malformed () = Format.kasprintf failwith "Git.branches: a line %S" line in
  match String.split_on_char ' ' line with
  | [ ref; oid ] -> (
      match String.strip_prefix ~prefix:heads_prefix ref with
      | Some name -> { name; head = Oid.of_string oid }
      | None -> malformed ())
  | _ -> malformed ()

let branches repo =
  git repo
    [
      "for-each-ref";
      "--sort=refname";
      "--format=%(refname) %(objectname)";
      heads_prefix;
    ]
  |> String.lines |> List.map branch_head

type checkout = { head : Oid.t; branch : string option; repo : repo }

(* The records of [git worktree list --porcelain -z]: each line ends in a NUL,
   and each record in another. *)
let worktree_records out =
  let add line = function
    | record :: records -> (line :: record) :: records
    | [] -> [ [ line ] ]
  in
  List.fold_right
    (fun line records ->
      if String.equal line "" then [] :: records else add line records)
    (String.split_on_char '\000' out)
    []

let checkout repo record =
  let attribute name =
    let prefix = Format.asprintf "%s " name in
    List.find_map (String.strip_prefix ~prefix) record
  in
  match (attribute "worktree", attribute "HEAD", attribute "prunable") with
  | Some root, Some head, None ->
      Some
        {
          head = Oid.of_string head;
          branch =
            Option.bind (attribute "branch")
              (String.strip_prefix ~prefix:heads_prefix);
          repo = { repo with root = Path.of_string root };
        }
  | _, _, _ -> None

let checkouts repo =
  git repo [ "worktree"; "list"; "--porcelain"; "-z" ]
  |> worktree_records
  |> List.filter_map (checkout repo)

type remote = { name : string; url : string }

let remotes repo =
  config_section repo "remote"
  |> List.filter_map @@ fun ({ name; value } : config_entry) ->
     match (Filename.check_suffix name ".url", value) with
     | true, Some url -> Some { name = Filename.chop_suffix name ".url"; url }
     | true, None | false, _ -> None

let is_ancestor repo oid ~of_ =
  git_opt repo
    [ "merge-base"; "--is-ancestor"; Oid.to_string oid; Oid.to_string of_ ]
  |> Option.is_some

let pull_request_ref n = Format.asprintf "refs/git-nit/pull/%d" n
let checked_out_pull_request repo n = resolve_ref repo (pull_request_ref n)

(* Under a directory of its own: git can't have both [pull/7] and
   [pull/7/base]. *)
let pull_request_base_ref n = Format.asprintf "refs/git-nit/pull-base/%d" n
let fetched_ref n = Format.asprintf "refs/git-nit/fetched/%d" n

type pull_request_base = Branch of string | At of Oid.t

(* Without [FETCH_HEAD], which any other fetch in the checkout rewrites. *)
let fetch_args = [ "fetch"; "--quiet"; "--no-tags"; "--no-write-fetch-head" ]

let resolve_fetched repo ref =
  match resolve_ref repo ref with
  | Some oid -> oid
  | None -> Format.kasprintf failwith "git fetched no %s" ref

let fetch_pull_request repo n ~remote ~base ref =
  let fetch base =
    let head = Format.asprintf "+%s:%s" ref (fetched_ref n) in
    ignore (git repo (fetch_args @ [ remote; head; base ]))
  in
  let tip =
    match base with
    | Branch branch ->
        let tracking = remote_ref (Format.asprintf "%s/%s" remote branch) in
        fetch (Format.asprintf "+%s:%s" (branch_ref branch) tracking);
        resolve_fetched repo tracking
    | At oid ->
        fetch (Oid.to_string oid);
        oid
  in
  ignore (git repo [ "update-ref"; pull_request_base_ref n; Oid.to_string tip ]);
  resolve_fetched repo (fetched_ref n)

let pull_request_merge_base repo n head =
  let base = pull_request_base_ref n in
  common_ancestor repo ~base head [ base ]

let fetch_commits repo ~remote oids =
  let fetched oids =
    let o =
      run repo.proc repo.root
        (fetch_args @ (remote :: List.map Oid.to_string oids))
    in
    o.code = Some 0
  in
  match oids with
  | [] -> []
  | _ :: _ when fetched oids -> []
  | _ :: _ ->
      (* Fails if the remote can't be reached, which says nothing of them. *)
      ignore (git repo [ "ls-remote"; remote; "HEAD" ]);
      (* One the remote doesn't have fails them all. *)
      oids |> List.filter (fun oid -> not (fetched [ oid ]))

let check_out_pull_request repo n ~branch ~worktree head =
  let set ref = ignore (git repo [ "update-ref"; ref; Oid.to_string head ]) in
  let checkouts = checkouts repo in
  let on_branch =
    checkouts
    |> List.find_opt @@ fun (c : checkout) ->
       Option.equal String.equal c.branch (Some branch)
  in
  match on_branch with
  | Some c ->
      (* Unlike a reset, it fails rather than overwrite a file that git doesn't
         track. *)
      ignore
        (git c.repo
           [
             "checkout";
             "--quiet";
             "--no-overwrite-ignore";
             "-B";
             branch;
             Oid.to_string head;
           ]);
      set (pull_request_ref n)
  | None ->
      set (branch_ref branch);
      set (pull_request_ref n);
      let is_in_use =
        checkouts
        |> List.exists (fun (c : checkout) -> Path.equal c.repo.root worktree)
      in
      (* Someone checked out another branch there: it's theirs to go back. *)
      if not is_in_use then
        (* Forced, as git still has the branch in a worktree that was deleted. *)
        ignore
          (git repo
             [
               "worktree";
               "add";
               "--quiet";
               "--force";
               Path.to_string worktree;
               branch;
             ])

let count repo revs =
  let out = git repo ("rev-list" :: "--count" :: revs) in
  match String.trim out |> int_of_string_opt with
  | Some n -> n
  | None -> Format.kasprintf failwith "Git.count: %S" out

type distance = { head : Oid.t; ahead : int; behind : int }

let distance repo heads head =
  let open Concurrently in
  let+ ahead = fun () -> count repo (ahead_revs heads head)
  and+ behind =
   fun () -> count repo (base_revs heads @ [ "--not"; Oid.to_string head ])
  in
  { head; ahead; behind }

let branch_distance line =
  match String.split_on_char ' ' line with
  | [ head; ahead; behind ] ->
      {
        head = Oid.of_string head;
        ahead = int_of_string ahead;
        behind = int_of_string behind;
      }
  | _ -> Format.kasprintf failwith "Git.distances: a line %S" line

(* How far every branch is from one commit, from a single git process. *)
let branch_distances repo tip =
  git repo
    [
      "for-each-ref";
      Format.asprintf "--format=%%(objectname) %%(ahead-behind:%a)" Oid.pp tip;
      heads_prefix;
    ]
  |> String.lines |> List.map branch_distance

(* How many commits are compared at once, each by two git processes. *)
let max_fibers = 4

let distances repo heads commits =
  let known =
    match heads.tip with Some tip -> branch_distances repo tip | None -> []
  in
  commits
  |> Eio.Fiber.List.map ~max_fibers @@ fun commit ->
     match List.find_opt (fun d -> Oid.equal d.head commit) known with
     | Some d -> d
     | None -> distance repo heads commit

(* Diffs *)

(* The files of a diff with what [.gitattributes] says of them at [oid]. *)
let with_attributes repo oid (files : file_diff list) =
  let attributes =
    files
    |> List.concat_map (fun (file : file_diff) ->
        Option.to_list file.old @ Option.to_list file.new_)
    |> List.map (fun (version : file_version) -> version.path)
    |> List.sort_uniq Path.compare
    |> attributes repo oid
  in
  let with_language (version : file_version) =
    { version with language = (attributes version.path).language }
  in
  files
  |> List.map @@ fun (file : file_diff) ->
     let generated =
       match (file.new_, file.old) with
       | Some version, _ | None, Some version ->
           (attributes version.path).generated
       | None, None -> failwith "Git.diff: a file with neither side"
     in
     {
       file with
       old = Option.map with_language file.old;
       new_ = Option.map with_language file.new_;
       generated;
     }

let diff repo ~from ~to_ =
  let files =
    git repo
      [
        "-c";
        "diff.suppressBlankEmpty=false";
        "-c";
        "diff.noprefix=false";
        "-c";
        "diff.mnemonicPrefix=false";
        "diff";
        "--raw";
        "-p";
        "-z";
        "-M";
        "-U3";
        "--no-abbrev";
        "--no-color";
        "--no-ext-diff";
        "--no-textconv";
        "--no-relative";
        "--submodule=short";
        Oid.to_string from;
        Oid.to_string to_;
        "--";
      ]
    |> Diff_parser.files |> with_attributes repo to_
  in
  { from_ = from; to_; files }

let renames repo ~(from : Oid.t) ~(to_ : Oid.t) =
  git repo
    [
      "diff";
      "-M";
      "--diff-filter=R";
      "--name-status";
      "-z";
      Oid.to_string from;
      Oid.to_string to_;
    ]
  |> Diff_parser.renames

let diff_hunks repo ~(from : Oid.t) ~(to_ : Oid.t) ~from_path ~to_path =
  git repo
    ([
       "--literal-pathspecs";
       "diff";
       "-U0";
       "--inter-hunk-context=0";
       "--diff-algorithm=default";
       "-M";
       "--no-ext-diff";
       "--no-color";
       Oid.to_string from;
       Oid.to_string to_;
       "--";
       Path.to_string from_path;
     ]
    @ if Path.equal from_path to_path then [] else [ Path.to_string to_path ])
  |> Diff_parser.hunk_spans
