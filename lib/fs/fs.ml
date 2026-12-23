type t = Eio.Fs.dir_ty Eio.Path.t

let eio fs path = Eio.Path.(fs / Path.to_string path)

(* A path through a file, as if it were a directory, is an error to Eio. *)
let kind fs path =
  match Eio.Path.kind ~follow:true (eio fs path) with
  | kind -> kind
  | exception Eio.Io (Eio.Exn.X (Eio_unix.Unix_error (ENOTDIR, _, _)), _) ->
      `Not_found

let exists fs path = kind fs path <> `Not_found
let is_file fs path = kind fs path = `Regular_file
let read fs path = Eio.Path.load (eio fs path)

let read_from fs path offset =
  Eio.Path.with_open_in (eio fs path) @@ fun file ->
  ignore (Eio.File.seek file (Optint.Int63.of_int offset) `Set : Optint.Int63.t);
  Eio.Flow.read_all file

let create = `Or_truncate 0o666
let write fs path text = Eio.Path.save ~create (eio fs path) text
let with_open_out fs path f = Eio.Path.with_open_out ~create (eio fs path) f
let read_dir fs path = List.map Path.of_string (Eio.Path.read_dir (eio fs path))

let rec make_temp_dir fs random ~prefix =
  let path =
    Path.(
      of_string (Filename.get_temp_dir_name ())
      / Format.asprintf "%s%08x" prefix (Random.State.bits random))
  in
  match Eio.Path.mkdir ~perm:0o700 (eio fs path) with
  | () -> path
  | exception Eio.Io (Eio.Fs.E (Already_exists _), _) ->
      make_temp_dir fs random ~prefix

let with_temp_dir fs ~prefix f =
  let path = make_temp_dir fs (Random.State.make_self_init ()) ~prefix in
  Fun.protect
    ~finally:(fun () -> Eio.Path.rmtree ~missing_ok:true (eio fs path))
    (fun () -> f path)

let canonicalize path =
  match
    Eio_unix.run_in_systhread (fun () -> Unix.realpath (Path.to_string path))
  with
  | resolved -> Some (Path.of_string resolved)
  | exception Unix.Unix_error _ -> None

let reason = function
  | Eio.Fs.E
      ( Already_exists (Eio_unix.Unix_error (code, _, _))
      | Not_found (Eio_unix.Unix_error (code, _, _))
      | Permission_denied (Eio_unix.Unix_error (code, _, _)) )
  | Eio.Exn.X (Eio_unix.Unix_error (code, _, _)) ->
      Unix.error_message code
  | error -> Format.asprintf "%a" Eio.Exn.pp_err error
