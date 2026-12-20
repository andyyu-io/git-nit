open Types
module String_set = Set.Make (String)

type proc = Eio_unix.Process.mgr_ty Eio.Resource.t
type repo = { proc : proc; root : string; common_dir : string }

let root r = r.root
let common_dir r = r.common_dir

type output = { code : int option; out : string; err : string }

let read_all source =
  Eio.Buf_read.parse_exn ~max_size:max_int Eio.Buf_read.take_all source

let run proc dir args =
  Eio.Switch.run @@ fun sw ->
  let out_r, out_w = Eio_unix.pipe sw in
  let err_r, err_w = Eio_unix.pipe sw in
  let child =
    Eio.Process.spawn ~sw proc ~stdout:out_w ~stderr:err_w
      ("git" :: "-C" :: dir :: args)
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
  {
    proc;
    root = first_line (ok proc dir [ "rev-parse"; "--show-toplevel" ]);
    common_dir =
      first_line
        (ok proc dir
           [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ]);
  }

let user_name repo =
  let args = [ "config"; "--get"; "user.name" ] in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> Some (first_line o.out)
  | Some 1 -> None
  | _ -> failed args o

let current_branch repo =
  let args = [ "symbolic-ref"; "--short"; "-q"; "HEAD" ] in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> first_line o.out
  | Some 1 -> Error.fail Detached_head
  | _ -> failed args o

let resolve_branch repo branch =
  let args =
    [
      "rev-parse";
      "--verify";
      "-q";
      Format.asprintf "refs/heads/%s^{commit}" branch;
    ]
  in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> Some (Oid.of_string (first_line o.out))
  | Some 1 -> None
  | _ -> failed args o

let merge_base repo ~base (head : Oid.t) =
  let base_head =
    match resolve_branch repo base with
    | Some oid -> oid
    | None -> Error.fail (Branch_not_found base)
  in
  let args = [ "merge-base"; Oid.to_string base_head; Oid.to_string head ] in
  let o = run repo.proc repo.root args in
  match o.code with
  | Some 0 -> Oid.of_string (first_line o.out)
  | Some 1 -> Error.fail (No_merge_base (base, head))
  | _ -> failed args o

let file_lines repo (oid : Oid.t) path =
  let listed =
    ok repo.proc repo.root
      [ "ls-tree"; "--name-only"; Oid.to_string oid; "--"; path ]
  in
  if String.equal (first_line listed) path then
    Some
      (lines
         (ok repo.proc repo.root
            [ "cat-file"; "blob"; Format.asprintf "%a:%s" Oid.pp oid path ]))
  else None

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

let commits repo ~from ~to_ =
  parse_commits
    (String.split_on_char '\000'
       (ok repo.proc repo.root
          [
            "log";
            "--no-color";
            "--no-show-signature";
            "--reverse";
            Format.asprintf "--format=%s" commit_format;
            Format.asprintf "%a..%a" Oid.pp from Oid.pp to_;
            "--";
          ]))

(* Diffs: [--raw -z] names each file without quoting; the patch after it has
   one section per file, in the same order, from which only hunks are read. *)

type raw_entry = {
  status : file_status;
  similarity : int option;
  old : file_version option;
  new_ : file_version option;
}

let mode = function
  | "000000" -> None
  | "100644" -> Some `Regular
  | "100755" -> Some `Executable
  | "120000" -> Some `Symlink
  | "160000" -> Some `Submodule
  | m -> Format.kasprintf failwith "Git.diff: unknown file mode %s" m

let status_of_letter = function
  | 'A' -> `Added
  | 'D' -> `Deleted
  | 'M' -> `Modified
  | 'R' -> `Renamed
  | 'C' -> `Copied
  | 'T' -> `Type_changed
  | c -> Format.kasprintf failwith "Git.diff: unexpected status %c" c

let version mode blob path =
  Option.map (fun mode -> { path; blob = Blob_id.of_string blob; mode }) mode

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
              old = version (mode old_mode) old_blob old_path;
              new_ = version (mode new_mode) new_blob new_path;
            }
          in
          parse_raw (entry :: acc) rest
      | _ -> Format.kasprintf failwith "Git.diff: a raw entry %S" meta)
  | [] -> (List.rev acc, "")

let starts_with prefix s = String.starts_with ~prefix s

let rest_after prefix s =
  String.sub s (String.length prefix) (String.length s - String.length prefix)

(* "-a,b" or "-a" as (start, count). *)
let range s =
  let s = String.sub s 1 (String.length s - 1) in
  match String.split_on_char ',' s with
  | [ start ] -> (int_of_string start, 1)
  | [ start; count ] -> (int_of_string start, int_of_string count)
  | _ -> Format.kasprintf failwith "Git.diff: a hunk range %S" s

type hunk_header = {
  old_start : int;
  old_count : int;
  new_start : int;
  new_count : int;
  heading : string;
}

let hunk_header line =
  let body = rest_after "@@ " line in
  let close =
    match Str_find.find body " @@" with
    | Some i -> i
    | None -> Format.kasprintf failwith "Git.diff: a hunk header %S" line
  in
  let after =
    rest_after " @@" (String.sub body close (String.length body - close))
  in
  match String.split_on_char ' ' (String.sub body 0 close) with
  | [ old_range; new_range ] ->
      let old_start, old_count = range old_range in
      let new_start, new_count = range new_range in
      {
        old_start;
        old_count;
        new_start;
        new_count;
        heading =
          (if starts_with " " after then rest_after " " after else after);
      }
  | _ -> Format.kasprintf failwith "Git.diff: a hunk header %S" line

let no_newline : diff_line -> diff_line = function
  | `Context l -> `Context { l with no_newline = true }
  | `Added l -> `Added { l with no_newline = true }
  | `Deleted l -> `Deleted { l with no_newline = true }

(* The lines of one hunk, up to the next hunk or the end of the section. *)
let rec hunk_lines ~old_n ~new_n acc = function
  | line :: rest when starts_with " " line ->
      let l =
        `Context
          {
            old = old_n;
            new_ = new_n;
            text = rest_after " " line;
            no_newline = false;
          }
      in
      hunk_lines ~old_n:(old_n + 1) ~new_n:(new_n + 1) (l :: acc) rest
  | line :: rest when starts_with "+" line ->
      let l =
        `Added { n = new_n; text = rest_after "+" line; no_newline = false }
      in
      hunk_lines ~old_n ~new_n:(new_n + 1) (l :: acc) rest
  | line :: rest when starts_with "-" line ->
      let l =
        `Deleted { n = old_n; text = rest_after "-" line; no_newline = false }
      in
      hunk_lines ~old_n:(old_n + 1) ~new_n (l :: acc) rest
  | line :: rest when starts_with "\\" line -> (
      match acc with
      | last :: acc -> hunk_lines ~old_n ~new_n (no_newline last :: acc) rest
      | [] -> failwith "Git.diff: a no-newline marker before any line")
  | rest -> (List.rev acc, rest)

(* A hunk's first line number on a side; git gives the line before it when
   the side has none. *)
let first_line_no start count = if count = 0 then start + 1 else start

let rec hunks acc = function
  | line :: rest when starts_with "@@ " line ->
      let h = hunk_header line in
      let lines, rest =
        hunk_lines
          ~old_n:(first_line_no h.old_start h.old_count)
          ~new_n:(first_line_no h.new_start h.new_count)
          [] rest
      in
      hunks
        ({
           old_start = h.old_start;
           old_count = h.old_count;
           new_start = h.new_start;
           new_count = h.new_count;
           heading = h.heading;
           lines;
         }
        :: acc)
        rest
  | [] -> List.rev acc
  | line :: _ -> Format.kasprintf failwith "Git.diff: unexpected line %S" line

(* A section's header runs up to its first hunk, or says it is binary. *)
let rec changes = function
  | line :: _ when starts_with "Binary files " line -> `Binary
  | line :: _ as lines when starts_with "@@ " line -> `Text (hunks [] lines)
  | _ :: rest -> changes rest
  | [] -> `Text []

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

let changed_paths repo (a : Oid.t) (b : Oid.t) =
  String_set.of_list
    (lines
       (ok repo.proc repo.root
          [
            "diff";
            "--name-only";
            "--no-renames";
            Oid.to_string a;
            Oid.to_string b;
          ]))
