open Model
open Types

let run_command stdenv repo command ~out_dir ~log =
  Eio.Switch.run @@ fun sw ->
  let variable = Format.asprintf "%s=" Index_command.out_dir_variable in
  let inherited =
    Unix.environment () |> Array.to_list
    |> List.filter @@ fun entry ->
       not (String.starts_with ~prefix:variable entry)
  in
  let child =
    Eio.Process.spawn ~sw
      (Eio.Stdenv.process_mgr stdenv)
      ~cwd:(Fs.eio (Eio.Stdenv.fs stdenv) (Git.root repo))
      ~stdin:(Eio.Flow.string_source "")
      ~stdout:log ~stderr:log
      ~env:
        (Format.asprintf "%s%a" variable Path.pp out_dir :: inherited
        |> Array.of_list)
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
    Fs.read_dir fs dir
    |> List.filter @@ fun name ->
       Path.extension name = Some "scip" && Fs.is_file fs (Path.join dir name)
  in
  if names = [] then Error.fail (No_scip_files command);
  let root = Git.root repo in
  let tracked = Hashtbl.create 1024 in
  Git.tracked_files repo
  |> List.iter (fun path -> Hashtbl.replace tracked path ());
  let load path = Fs.read fs (Path.join root path) in
  names
  |> List.concat_map @@ fun name ->
     match
       Fs.read fs (Path.join dir name)
       |> Scip.read ~root ~tracked:(Hashtbl.mem tracked) ~load
     with
     | Ok documents -> documents
     | Error problem -> Error.fail (Invalid_scip_file (name, problem))

type indexed = {
  commit : Oid.t;
  files : int;
  occurrences : int;
  errors : index_errors option;
}

let indexed commit (documents : Scip.document list) errors =
  {
    commit;
    files =
      documents
      |> List.map (fun (d : Scip.document) -> d.path)
      |> List.sort_uniq Path.compare
      |> List.length;
    occurrences =
      documents
      |> List.fold ~init:0 (fun total (d : Scip.document) ->
          total + List.length d.occurrences);
    errors;
  }

let run stdenv repo command ~log =
  let fs = Eio.Stdenv.fs stdenv in
  let commit = Git.head repo in
  if Git.has_changes repo then Error.fail Uncommitted_changes;
  let documents =
    Fs.with_temp_dir fs ~prefix:"git-nit-index" @@ fun out_dir ->
    run_command stdenv repo command ~out_dir ~log;
    read_scip_files fs repo command out_dir
  in
  if Git.has_changes repo || not (Oid.equal commit (Git.head repo)) then
    Error.fail Changed_while_indexing;
  Index_store.with_open stdenv repo @@ fun store ->
  Index_store.replace store commit documents;
  Index_store.read store @@ fun tx ->
  Option.bind (Index_store.find tx commit) (Index_store.errors tx)
  |> indexed commit documents
