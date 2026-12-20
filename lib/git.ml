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
