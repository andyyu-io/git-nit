open Types
module String_set = Set.Make (String)

type repo = { root : string; common_dir : string }

let root r = r.root
let common_dir r = r.common_dir

type output = { code : int option; out : string; err : string }

let run dir args =
  let argv = Array.of_list ("git" :: "-C" :: dir :: args) in
  let out_ch, in_ch, err_ch =
    Unix.open_process_args_full "git" argv (Unix.environment ())
  in
  close_out in_ch;
  let out = In_channel.input_all out_ch in
  let err = In_channel.input_all err_ch in
  let code =
    match Unix.close_process_full (out_ch, in_ch, err_ch) with
    | Unix.WEXITED n -> Some n
    | Unix.WSIGNALED _ | Unix.WSTOPPED _ -> None
  in
  { code; out; err }

let failed args (o : output) = Error.fail (Git_failed (args, o.err))

let ok dir args =
  let o = run dir args in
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

let discover dir =
  {
    root = first_line (ok dir [ "rev-parse"; "--show-toplevel" ]);
    common_dir =
      first_line
        (ok dir [ "rev-parse"; "--path-format=absolute"; "--git-common-dir" ]);
  }

let current_branch repo =
  let args = [ "symbolic-ref"; "--short"; "-q"; "HEAD" ] in
  let o = run repo.root args in
  match o.code with
  | Some 0 -> first_line o.out
  | Some 1 -> Error.fail Detached_head
  | _ -> failed args o

let resolve_branch repo branch =
  let args =
    [ "rev-parse"; "--verify"; "-q"; "refs/heads/" ^ branch ^ "^{commit}" ]
  in
  let o = run repo.root args in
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
  let o = run repo.root args in
  match o.code with
  | Some 0 -> Oid.of_string (first_line o.out)
  | Some 1 -> Error.fail (No_merge_base (base, head))
  | _ -> failed args o

let file_lines repo (oid : Oid.t) path =
  let listed =
    ok repo.root [ "ls-tree"; "--name-only"; Oid.to_string oid; "--"; path ]
  in
  if String.equal (first_line listed) path then
    Some
      (lines
         (ok repo.root [ "cat-file"; "blob"; Oid.to_string oid ^ ":" ^ path ]))
  else None

let changed_paths repo (a : Oid.t) (b : Oid.t) =
  String_set.of_list
    (lines
       (ok repo.root
          [
            "diff";
            "--name-only";
            "--no-renames";
            Oid.to_string a;
            Oid.to_string b;
          ]))
