open Model
open Types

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
      ~cwd:(Fs.eio (Eio.Stdenv.fs stdenv) (Git.root repo))
      ~stdin:(Eio.Flow.string_source "")
      ~stdout:log ~stderr:log
      ~env:
        (Array.of_list
           (Format.asprintf "%s%a" variable Path.pp out_dir :: inherited))
      [ "sh"; "-c"; command ]
  in
  match Eio.Process.await child with
  | `Exited 0 -> ()
  | `Exited code -> Error.fail (Index_command_failed (command, Exited code))
  | `Signaled signal ->
      Error.fail (Index_command_failed (command, Signaled signal))

(* The documents of every SCIP file in a directory. *)
let read_scip_files fs repo command dir =
  let names =
    List.filter
      (fun name ->
        Path.extension name = Some "scip" && Fs.is_file fs (Path.join dir name))
      (Fs.read_dir fs dir)
  in
  if names = [] then Error.fail (No_scip_files command);
  let root = Git.root repo in
  let tracked = Hashtbl.create 1024 in
  List.iter
    (fun path -> Hashtbl.replace tracked path ())
    (Git.tracked_files repo);
  let load path = Fs.read fs (Path.join root path) in
  List.concat_map
    (fun name ->
      match
        Scip.read ~root ~tracked:(Hashtbl.mem tracked) ~load
          (Fs.read fs (Path.join dir name))
      with
      | Ok documents -> documents
      | Error problem -> Error.fail (Invalid_scip_file (name, problem)))
    names

type indexed = { commit : Oid.t; files : int; occurrences : int }

let indexed commit (documents : Scip.document list) =
  let paths = List.map (fun (d : Scip.document) -> d.path) documents in
  {
    commit;
    files = List.length (List.sort_uniq Path.compare paths);
    occurrences =
      List.fold_left
        (fun total (d : Scip.document) -> total + List.length d.occurrences)
        0 documents;
  }

let run stdenv repo command ~log =
  let fs = Eio.Stdenv.fs stdenv in
  let commit = Git.head repo in
  if Git.has_changes repo then Error.fail Uncommitted_changes;
  let documents =
    Fs.with_temp_dir fs ~prefix:"git-nit-index" (fun out_dir ->
        run_command stdenv repo command ~out_dir ~log;
        read_scip_files fs repo command out_dir)
  in
  if Git.has_changes repo || not (Oid.equal commit (Git.head repo)) then
    Error.fail Changed_while_indexing;
  Index_store.with_open stdenv repo (fun store ->
      Index_store.replace store commit documents);
  indexed commit documents
