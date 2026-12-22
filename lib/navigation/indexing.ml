open Model
open Types

let with_temp_dir stdenv f =
  let name = Filename.temp_dir "git-nit-index" "" in
  let dir = Eio.Path.(Eio.Stdenv.fs stdenv / name) in
  Fun.protect
    ~finally:(fun () -> Eio.Path.rmtree ~missing_ok:true dir)
    (fun () -> f name dir)

let run_command stdenv repo command ~out_dir ~log =
  Eio.Switch.run @@ fun sw ->
  let variable = Format.asprintf "%s=" Index_command.out_dir_variable in
  let inherited =
    List.filter
      (fun entry -> not (String.starts_with ~prefix:variable entry))
      (Array.to_list (Unix.environment ()))
  in
  let child =
    Eio.Process.spawn ~sw
      (Eio.Stdenv.process_mgr stdenv)
      ~cwd:Eio.Path.(Eio.Stdenv.fs stdenv / Git.root repo)
      ~stdin:(Eio.Flow.string_source "")
      ~stdout:log ~stderr:log
      ~env:
        (Array.of_list (Format.asprintf "%s%s" variable out_dir :: inherited))
      [ "sh"; "-c"; command ]
  in
  match Eio.Process.await child with
  | `Exited 0 -> ()
  | `Exited code -> Error.fail (Index_command_failed (command, Exited code))
  | `Signaled signal ->
      Error.fail (Index_command_failed (command, Signaled signal))

(* The documents of every SCIP file in a directory. *)
let read_scip_files stdenv repo command dir =
  let names =
    List.filter
      (fun name ->
        Filename.check_suffix name ".scip" && Eio.Path.(is_file (dir / name)))
      (Eio.Path.read_dir dir)
  in
  if names = [] then Error.fail (No_scip_files command);
  let root = Git.root repo in
  let tracked = Hashtbl.create 1024 in
  List.iter
    (fun path -> Hashtbl.replace tracked path ())
    (Git.tracked_files repo);
  let load path = Eio.Path.(load (Eio.Stdenv.fs stdenv / root / path)) in
  List.concat_map
    (fun name ->
      match
        Scip.read ~root ~tracked:(Hashtbl.mem tracked) ~load
          (Eio.Path.load Eio.Path.(dir / name))
      with
      | Ok documents -> documents
      | Error problem -> Error.fail (Invalid_scip_file (name, problem)))
    names

let store stdenv repo commit documents =
  Eio.Switch.run @@ fun sw ->
  let store =
    Index_store.open_ ~sw
      ~stdenv:(stdenv :> Caqti_eio.stdenv)
      (Index_store.path ~common_dir:(Git.common_dir repo))
  in
  Fun.protect
    ~finally:(fun () -> Index_store.close store)
    (fun () -> Index_store.replace store commit documents)

type indexed = { commit : Oid.t; files : int; occurrences : int }

let indexed commit (documents : Scip.document list) =
  let paths = List.map (fun (d : Scip.document) -> d.path) documents in
  {
    commit;
    files = List.length (List.sort_uniq String.compare paths);
    occurrences =
      List.fold_left
        (fun total (d : Scip.document) -> total + List.length d.occurrences)
        0 documents;
  }

let run stdenv repo command ~log =
  let commit = Git.head repo in
  if Git.has_changes repo then Error.fail Uncommitted_changes;
  let documents =
    with_temp_dir stdenv (fun out_dir dir ->
        run_command stdenv repo command ~out_dir ~log;
        read_scip_files stdenv repo command dir)
  in
  if Git.has_changes repo || not (Oid.equal commit (Git.head repo)) then
    Error.fail Changed_while_indexing;
  store stdenv repo commit documents;
  indexed commit documents
