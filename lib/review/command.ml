type output = Stderr | File of string

let grace_seconds = 2.0
let poll_seconds = 0.02

(* Whether the group had a process to signal. macOS says EPERM of a group with
   only zombies left. *)
let signal_group leader signal =
  match Unix.kill (-leader) signal with
  | () -> true
  | exception Unix.Unix_error ((ESRCH | EPERM), _, _) -> false

let rec wait_until_gone clock leader =
  if signal_group leader 0 then begin
    Eio.Time.sleep clock poll_seconds;
    wait_until_gone clock leader
  end

let stop_group clock leader =
  if signal_group leader Sys.sigterm then
    match
      Eio.Time.with_timeout clock grace_seconds (fun () ->
          Ok (wait_until_gone clock leader))
    with
    | Ok () -> ()
    | Error `Timeout -> ignore (signal_group leader Sys.sigkill : bool)

let open_fd ~sw path flags =
  Eio_unix.Fd.of_unix ~sw ~close_unix:true
    (Unix.openfile path (O_CLOEXEC :: flags) 0o644)

let output_fd ~sw = function
  | Stderr -> Eio_unix.Fd.stderr
  | File path -> open_fd ~sw path [ O_WRONLY; O_CREAT; O_TRUNC ]

let run (stdenv : Eio_unix.Stdenv.base) ~cwd ~env ~output command =
  Eio.Switch.run @@ fun sw ->
  let input = open_fd ~sw "/dev/null" [ O_RDONLY ] in
  let output = output_fd ~sw output in
  let child =
    Eio_unix.Process.spawn_unix ~sw
      (Eio.Stdenv.process_mgr stdenv)
      ~cwd:Eio.Path.(Eio.Stdenv.fs stdenv / cwd)
      ~pgid:0
      ~fds:
        [
          (0, input, `Blocking); (1, output, `Blocking); (2, output, `Blocking);
        ]
      ~env [ "sh"; "-c"; command ]
  in
  match Eio.Process.await child with
  | ended -> ended
  | exception (Eio.Cancel.Cancelled _ as e) ->
      Eio.Cancel.protect (fun () ->
          stop_group (Eio.Stdenv.clock stdenv) (Eio.Process.pid child));
      raise e
