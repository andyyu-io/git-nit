type t = Eio.Fs.dir_ty Eio.Path.t
type byte_source = Eio.Flow.source_ty Eio.Resource.t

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
let with_open_in fs path f = Eio.Path.with_open_in (eio fs path) f
let create = `Or_truncate 0o666
let write fs path text = Eio.Path.save ~create (eio fs path) text
let with_open_out fs path f = Eio.Path.with_open_out ~create (eio fs path) f

let read_dir fs path =
  eio fs path |> Eio.Path.read_dir |> List.map Path.of_string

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

(* One path for a file however its directory is reached. *)
let resolved path =
  let ( let* ) = Option.bind in
  let* directory = Path.parent path in
  let* name = Path.file_name path in
  let* directory = canonicalize directory in
  Some Path.(directory / name)

(* A process can take its own [Unix.lockf] locks again, and closing the file
   frees them, so those are kept here too. *)
let locked = ref []

let with_lock path f =
  let path = resolved path |> Option.value ~default:path in
  let is_held = List.exists (Path.equal path) !locked in
  if is_held then None
  else begin
    locked := path :: !locked;
    Fun.protect ~finally:(fun () ->
        locked := List.filter (fun held -> not (Path.equal path held)) !locked)
    @@ fun () ->
    let fd =
      Eio_unix.run_in_systhread @@ fun () ->
      Unix.openfile (Path.to_string path) [ O_RDWR; O_CREAT; O_CLOEXEC ] 0o600
    in
    Fun.protect ~finally:(fun () -> Unix.close fd) @@ fun () ->
    match Unix.lockf fd F_TLOCK 0 with
    | () -> Some (f ())
    | exception Unix.Unix_error ((EAGAIN | EACCES), _, _) -> None
  end

let reason = function
  | Eio.Fs.E
      ( Already_exists (Eio_unix.Unix_error (code, _, _))
      | Not_found (Eio_unix.Unix_error (code, _, _))
      | Permission_denied (Eio_unix.Unix_error (code, _, _)) )
  | Eio.Exn.X (Eio_unix.Unix_error (code, _, _)) ->
      Unix.error_message code
  | error -> Format.asprintf "%a" Eio.Exn.pp_err error
