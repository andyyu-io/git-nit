open Model

type proc = Eio_unix.Process.mgr_ty Eio.Resource.t

type running = {
  child : Eio_unix.Process.ty Eio.Resource.t;
  requests : Eio_unix.sink_ty Eio.Resource.t;
  answers : Eio.Buf_read.t;
  close : unit -> unit;
  errors : string Eio.Promise.t;
}

type t = {
  sw : Eio.Switch.t;
  proc : proc;
  args : string list;
  lock : Eio.Mutex.t;
  mutable running : running option;
}

let make ~sw proc args =
  { sw; proc; args; lock = Eio.Mutex.create (); running = None }

let read_errors sw source =
  let errors, resolve = Eio.Promise.create () in
  Eio.Fiber.fork_daemon ~sw (fun () ->
      let text = Buffer.create 64 in
      (try Eio.Flow.copy source (Eio.Flow.buffer_sink text)
       with Eio.Io _ -> ());
      Eio.Flow.close source;
      Eio.Promise.resolve resolve (Buffer.contents text);
      `Stop_daemon);
  errors

let start t =
  let sw = t.sw in
  let in_r, in_w = Eio_unix.pipe sw in
  let out_r, out_w = Eio_unix.pipe sw in
  let err_r, err_w = Eio_unix.pipe sw in
  let child =
    Eio.Process.spawn ~sw t.proc ~stdin:in_r ~stdout:out_w ~stderr:err_w
      ("git" :: t.args)
  in
  Eio.Flow.close in_r;
  Eio.Flow.close out_w;
  Eio.Flow.close err_w;
  let running =
    {
      child;
      requests = in_w;
      answers = Eio.Buf_read.of_flow ~max_size:65536 out_r;
      close =
        (fun () ->
          Eio.Flow.close in_w;
          Eio.Flow.close out_r);
      errors = read_errors sw err_r;
    }
  in
  t.running <- Some running;
  running

let end_ t { child; close; _ } =
  t.running <- None;
  Eio.Process.signal child Sys.sigkill;
  close ()

type 'a exchange = Answered of 'a | Died of running

let exchange t running request read =
  match
    Eio.Flow.copy_string request running.requests;
    read running.answers
  with
  | answer -> Answered answer
  | exception (End_of_file | Eio.Io _) ->
      end_ t running;
      Died running
  | exception e ->
      let bt = Printexc.get_raw_backtrace () in
      end_ t running;
      Printexc.raise_with_backtrace e bt

let ask_new t request read =
  match exchange t (start t) request read with
  | Answered answer -> answer
  | Died { errors; _ } ->
      Error.fail (Git_failed (t.args, Eio.Promise.await errors))

let locked t f = Eio.Mutex.use_ro t.lock @@ fun () -> Eio.Cancel.protect f

let ask t request read =
  locked t @@ fun () ->
  match t.running with
  | None -> ask_new t request read
  | Some running -> (
      match exchange t running request read with
      | Answered answer -> answer
      | Died _ -> ask_new t request read)

let stop t = locked t @@ fun () -> Option.iter (end_ t) t.running
