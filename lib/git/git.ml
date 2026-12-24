open Model
open Types

module Log =
  (val Logging.source "git-nit.git" ~doc:"The git commands that are run")

let args_field =
  Logging.field "args" ~doc:"What git was asked." @@ fun args ->
  `List (List.map (fun arg -> `String arg) args)

let code_field =
  Logging.field "exit_code" ~doc:"Git's exit code, null if a signal ended it."
    (function
    | Some code -> `Int code
    | None -> `Null)

type proc = Eio_unix.Process.mgr_ty Eio.Resource.t
type repo = { proc : proc; root : Path.t; common_dir : Path.t }

let root r = r.root
let common_dir r = r.common_dir

type output = { code : int option; out : string; err : string }

let read_all source =
  Eio.Buf_read.parse_exn ~max_size:max_int Eio.Buf_read.take_all source

let run proc dir args =
  let elapsed = Logging.stopwatch () in
  Eio.Switch.run @@ fun sw ->
  let out_r, out_w = Eio_unix.pipe sw in
  let err_r, err_w = Eio_unix.pipe sw in
  let child =
    Eio.Process.spawn ~sw proc ~stdout:out_w ~stderr:err_w
      ("git" :: "-C" :: Path.to_string dir :: args)
  in
  Eio.Flow.close out_w;
  Eio.Flow.close err_w;
  let out, err =
    Eio.Fiber.pair (fun () -> read_all out_r) (fun () -> read_all err_r)
  in
  let code =
    match Eio.Process.await child with
    | `Exited n -> Some n
    | `Signaled _ -> None
  in
  Log.debug (fun m ->
      m "ran git"
        ~tags:
          Logs.Tag.(
            empty |> add args_field args |> add code_field code
            |> add Logging.duration (elapsed ())));
  { code; out; err }

let failed args (o : output) = Error.fail (Git_failed (args, o.err))

let ok proc dir args =
  let o = run proc dir args in
  match o.code with Some 0 -> o.out | _ -> failed args o

let first_line s =
  String.trim
    (match String.index_opt s '\n' with
    | Some i -> String.sub s 0 i
    | None -> s)

let lines s =
  match List.rev (String.split_on_char '\n' s) with
  | "" :: rest -> List.rev rest
  | all -> List.rev all

let discover proc dir =
  let path args =
    Path.of_string (first_line (ok proc dir ("rev-parse" :: args)))
  in
  {
    proc;
    root = path [ "--show-toplevel" ];
    common_dir = path [ "--path-format=absolute"; "--git-common-dir" ];
  }

type config_source = Config | File of Path.t | Blob of Blob_id.t

let config_value ?(source = Config) repo name =
  let from =
    match source with
    | Config -> []
    | File path -> [ "--file"; Path.to_string path ]
    | Blob blob -> [ "--blob"; Blob_id.to_string blob ]
  in
  let args = ("config" :: from) @ [ "--get"; name ] in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> Some (first_line o.out)
  | Some 1 -> None
  | _ -> failed args o

let set_local_config repo name value =
  ignore (ok repo.proc repo.root [ "config"; "--local"; name; value ])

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
  let n = String.length prefix in
  if String.length full <= n || not (String.equal (String.sub full 0 n) prefix)
  then Format.kasprintf failwith "git config listed %s, outside %s" full prefix;
  { name = String.sub full n (String.length full - n); value }

let config_section repo section =
  let prefix = Format.asprintf "%s." section in
  let pattern =
    Format.asprintf "^%s"
      (String.concat "\\." (String.split_on_char '.' prefix))
  in
  let args = [ "config"; "-z"; "--get-regexp"; pattern ] in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 ->
      List.filter_map
        (function "" -> None | e -> Some (config_entry ~prefix e))
        (String.split_on_char '\000' o.out)
  | Some 1 -> []
  | _ -> failed args o

let current_branch repo =
  let args = [ "symbolic-ref"; "--short"; "-q"; "HEAD" ] in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> first_line o.out
  | Some 1 -> Error.fail Detached_head
  | _ -> failed args o

let resolve_ref repo ref =
  let args =
    [ "rev-parse"; "--verify"; "-q"; Format.asprintf "%s^{commit}" ref ]
  in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> Some (Oid.of_string (first_line o.out))
  | Some 1 -> None
  | _ -> failed args o

let branch_ref branch = Format.asprintf "refs/heads/%s" branch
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
  let listed =
    ok repo.proc repo.root
      [
        "for-each-ref";
        "--format=%(refname) %(objectname) %(upstream) %(upstream:trackshort)";
        branch_ref branch;
      ]
  in
  List.find_map
    (fun line ->
      match String.split_on_char ' ' line with
      | [ ref; local; upstream_ref; track ] ->
          (* The pattern also lists the branches under [branch/]. *)
          if String.equal ref (branch_ref branch) then
            Some
              (tracked repo ~local:(Oid.of_string local) ~upstream_ref ~track)
          else None
      | _ -> Format.kasprintf failwith "Git.base_heads: a line %S" line)
    (lines listed)

let base_revs { local; upstream; tip = _ } =
  List.map Oid.to_string (local :: Option.to_list upstream)

let merge_base repo ~base (head : Oid.t) =
  let heads =
    match base_heads repo base with
    | Some heads -> heads
    | None -> Error.fail (Branch_not_found base)
  in
  let args = "merge-base" :: Oid.to_string head :: base_revs heads in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> Oid.of_string (first_line o.out)
  | Some 1 -> Error.fail (No_merge_base (base, head))
  | _ -> failed args o

let head repo =
  Oid.of_string
    (first_line
       (ok repo.proc repo.root [ "rev-parse"; "--verify"; "HEAD^{commit}" ]))

let has_changes repo =
  not
    (String.equal ""
       (ok repo.proc repo.root
          [
            "--no-optional-locks";
            "status";
            "--porcelain";
            "--untracked-files=no";
          ]))

let tracked_files repo =
  List.filter_map
    (function "" -> None | path -> Some (Path.of_string path))
    (String.split_on_char '\000' (ok repo.proc repo.root [ "ls-files"; "-z" ]))

(* A file's mode as git prints it; none for no file. *)
let mode = function
  | "000000" -> None
  | "100644" -> Some `Regular
  | "100755" -> Some `Executable
  | "120000" -> Some `Symlink
  | "160000" -> Some `Submodule
  | m -> Format.kasprintf failwith "Git.mode: unknown file mode %s" m

let version mode blob path =
  Option.map (fun mode -> { path; blob = Blob_id.of_string blob; mode }) mode

(* [ls-tree -z] prints an entry as [<mode> <type> <id>], a tab and the path. *)
let file repo (oid : Oid.t) path =
  let listed =
    ok repo.proc repo.root
      [ "ls-tree"; "-z"; Oid.to_string oid; "--"; Path.to_string path ]
  in
  match String.split_on_char '\t' listed with
  | [ entry; _ ] -> (
      match String.split_on_char ' ' entry with
      | [ _; "tree"; _ ] -> None
      | [ bits; _; id ] -> version (mode bits) id path
      | _ -> Format.kasprintf failwith "git ls-tree printed %S" listed)
  | _ -> None

let file_lines repo oid path =
  Option.map
    (fun (file : file_version) ->
      lines
        (ok repo.proc repo.root
           [ "cat-file"; "blob"; Blob_id.to_string file.blob ]))
    (file repo oid path)

let exists repo spec =
  let args = [ "rev-parse"; "--verify"; "-q"; spec ] in
  let o = run repo.proc repo.root args in
  match o.code with Some 0 -> true | Some 1 -> false | _ -> failed args o

let commit_exists repo oid =
  exists repo (Format.asprintf "%a^{commit}" Oid.pp oid)

let blob repo id =
  if exists repo (Format.asprintf "%a^{blob}" Blob_id.pp id) then
    Some (ok repo.proc repo.root [ "cat-file"; "blob"; Blob_id.to_string id ])
  else None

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
          List.map Oid.of_string
            (List.filter (fun p -> p <> "") (String.split_on_char ' ' parents));
        author;
        authored_at = Time.of_string authored_at;
        subject;
        body = drop_trailing_newlines body;
      }
      :: parse_commits rest
  | [] | [ _ ] -> []
  | _ :: _ :: _ -> failwith "Git.commits: a record with fewer than six fields"

let log repo args =
  parse_commits
    (String.split_on_char '\000'
       (ok repo.proc repo.root
          ([
             "log";
             "--no-color";
             "--no-show-signature";
             Format.asprintf "--format=%s" commit_format;
           ]
          @ args @ [ "--" ])))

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

let after_prefix prefix s =
  if String.starts_with ~prefix s then
    let n = String.length prefix in
    Some (String.sub s n (String.length s - n))
  else None

let branch_head line =
  let malformed () = Format.kasprintf failwith "Git.branches: a line %S" line in
  match String.split_on_char ' ' line with
  | [ ref; oid ] -> (
      match after_prefix heads_prefix ref with
      | Some name -> { name; head = Oid.of_string oid }
      | None -> malformed ())
  | _ -> malformed ()

let branches repo =
  List.map branch_head
    (lines
       (ok repo.proc repo.root
          [
            "for-each-ref";
            "--sort=refname";
            "--format=%(refname) %(objectname)";
            heads_prefix;
          ]))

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
    List.find_map (after_prefix (Format.asprintf "%s " name)) record
  in
  match (attribute "worktree", attribute "HEAD", attribute "prunable") with
  | Some root, Some head, None ->
      Some
        {
          head = Oid.of_string head;
          branch = Option.bind (attribute "branch") (after_prefix heads_prefix);
          repo = { repo with root = Path.of_string root };
        }
  | _, _, _ -> None

let checkouts repo =
  List.filter_map (checkout repo)
    (worktree_records
       (ok repo.proc repo.root [ "worktree"; "list"; "--porcelain"; "-z" ]))

let count repo revs =
  let out = ok repo.proc repo.root ("rev-list" :: "--count" :: revs) in
  match int_of_string_opt (first_line out) with
  | Some n -> n
  | None -> Format.kasprintf failwith "Git.count: %S" out

type distance = { head : Oid.t; ahead : int; behind : int }

let distance repo heads head =
  let ahead, behind =
    Eio.Fiber.pair
      (fun () -> count repo (ahead_revs heads head))
      (fun () -> count repo (base_revs heads @ [ "--not"; Oid.to_string head ]))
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
  List.map branch_distance
    (lines
       (ok repo.proc repo.root
          [
            "for-each-ref";
            Format.asprintf "--format=%%(objectname) %%(ahead-behind:%a)" Oid.pp
              tip;
            heads_prefix;
          ]))

(* How many commits are compared at once, each by two git processes. *)
let max_fibers = 4

let distances repo heads commits =
  let known =
    match heads.tip with Some tip -> branch_distances repo tip | None -> []
  in
  Eio.Fiber.List.map ~max_fibers
    (fun commit ->
      match List.find_opt (fun d -> Oid.equal d.head commit) known with
      | Some d -> d
      | None -> distance repo heads commit)
    commits

(* Diffs: [--raw -z] names each file without quoting; the patch after it has
   one section per file, in the same order, from which each file's hunks are
   kept as text. *)

type raw_entry = {
  status : file_status;
  similarity : int option;
  old : file_version option;
  new_ : file_version option;
}

let status_of_letter = function
  | 'A' -> `Added
  | 'D' -> `Deleted
  | 'M' -> `Modified
  | 'R' -> `Renamed
  | 'C' -> `Copied
  | 'T' -> `Type_changed
  | c -> Format.kasprintf failwith "Git.diff: unexpected status %c" c

(* Raw entries, and the patch text that follows them. *)
let rec parse_raw acc = function
  | "" :: patch -> (List.rev acc, String.concat "\000" patch)
  | meta :: rest -> (
      let fields =
        String.split_on_char ' ' (String.sub meta 1 (String.length meta - 1))
      in
      match fields with
      | [ old_mode; new_mode; old_blob; new_blob; status ] ->
          let letter = status.[0] in
          let similarity =
            int_of_string_opt (String.sub status 1 (String.length status - 1))
          in
          let old_path, new_path, rest =
            match (letter, rest) with
            | ('R' | 'C'), old_path :: new_path :: rest ->
                (old_path, new_path, rest)
            | _, path :: rest -> (path, path, rest)
            | _, [] -> failwith "Git.diff: a raw entry without a path"
          in
          let entry =
            {
              status = status_of_letter letter;
              similarity;
              old = version (mode old_mode) old_blob (Path.of_string old_path);
              new_ = version (mode new_mode) new_blob (Path.of_string new_path);
            }
          in
          parse_raw (entry :: acc) rest
      | _ -> Format.kasprintf failwith "Git.diff: a raw entry %S" meta)
  | [] -> (List.rev acc, "")

let starts_with prefix s = String.starts_with ~prefix s

(* A section's header runs up to its first hunk, or says it is binary. *)
let rec changes = function
  | line :: _ when starts_with "Binary files " line -> `Binary
  | line :: _ as lines when starts_with "@@ " line ->
      `Text (Format.asprintf "%s\n" (String.concat "\n" lines))
  | _ :: rest -> changes rest
  | [] -> `Text ""

let rec sections acc current = function
  | line :: rest when starts_with "diff --git " line ->
      let acc =
        match current with Some c -> List.rev c :: acc | None -> acc
      in
      sections acc (Some []) rest
  | line :: rest -> (
      match current with
      | Some c -> sections acc (Some (line :: c)) rest
      | None ->
          Format.kasprintf failwith "Git.diff: text before a section %S" line)
  | [] ->
      List.rev (match current with Some c -> List.rev c :: acc | None -> acc)

let diff repo ~from ~to_ =
  let out =
    ok repo.proc repo.root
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
  in
  let entries, patch = parse_raw [] (String.split_on_char '\000' out) in
  let sections = sections [] None (lines patch) in
  if List.length entries <> List.length sections then
    Format.kasprintf failwith "Git.diff: %d files but %d patch sections"
      (List.length entries) (List.length sections);
  {
    from_ = from;
    to_;
    files =
      List.map2
        (fun (e : raw_entry) section ->
          {
            status = e.status;
            old = e.old;
            new_ = e.new_;
            similarity = e.similarity;
            changes = changes section;
          })
        entries sections;
  }

(* "@@ -12,3 +14 @@ ..."; a missing count is 1. *)
let hunk_span line : Hunk_span.t option =
  let span s =
    match String.split_on_char ',' s with
    | [ start ] -> Some (int_of_string start, 1)
    | [ start; count ] -> Some (int_of_string start, int_of_string count)
    | _ -> None
  in
  match String.split_on_char ' ' line with
  | "@@" :: old :: new_ :: "@@" :: _
    when String.starts_with ~prefix:"-" old
         && String.starts_with ~prefix:"+" new_ -> (
      let tail s = String.sub s 1 (String.length s - 1) in
      match (span (tail old), span (tail new_)) with
      | Some (old_start, old_count), Some (new_start, new_count) ->
          Some { old_start; old_count; new_start; new_count }
      | _ -> None)
  | _ -> None

let renames repo ~(from : Oid.t) ~(to_ : Oid.t) =
  let rec pairs = function
    | status :: old_path :: new_path :: rest
      when String.starts_with ~prefix:"R" status ->
        (Path.of_string old_path, Path.of_string new_path) :: pairs rest
    | [] | [ "" ] -> []
    | fields ->
        Format.kasprintf failwith "git diff --name-status gave %S"
          (String.concat "\x00" fields)
  in
  ok repo.proc repo.root
    [
      "diff";
      "-M";
      "--diff-filter=R";
      "--name-status";
      "-z";
      Oid.to_string from;
      Oid.to_string to_;
    ]
  |> String.split_on_char '\x00'
  |> pairs

let diff_hunks repo ~(from : Oid.t) ~(to_ : Oid.t) ~from_path ~to_path =
  ok repo.proc repo.root
    ([
       "--literal-pathspecs";
       "diff";
       "-U0";
       "-M";
       "--no-ext-diff";
       "--no-color";
       Oid.to_string from;
       Oid.to_string to_;
       "--";
       Path.to_string from_path;
     ]
    @ if Path.equal from_path to_path then [] else [ Path.to_string to_path ])
  |> lines
  |> List.filter (String.starts_with ~prefix:"@@ ")
  |> List.map (fun l ->
      match hunk_span l with
      | Some h -> h
      | None -> Format.kasprintf failwith "git diff gave a hunk header %S" l)
