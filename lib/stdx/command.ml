type output = { code : int option; out : string; err : string }

let read_all source =
  Eio.Buf_read.parse_exn ~max_size:max_int Eio.Buf_read.take_all source

let run ?stdin proc args =
  Eio.Switch.run @@ fun sw ->
  let out_r, out_w = Eio.Process.pipe ~sw proc in
  let err_r, err_w = Eio.Process.pipe ~sw proc in
  let stdin = Option.map Eio.Flow.string_source stdin in
  let child =
    Eio.Process.spawn ~sw proc ?stdin ~stdout:out_w ~stderr:err_w args
  in
  Eio.Flow.close out_w;
  Eio.Flow.close err_w;
  let open Concurrently in
  let+ out = fun () -> read_all out_r and+ err = fun () -> read_all err_r in
  let code =
    match Eio.Process.await child with
    | `Exited n -> Some n
    | `Signaled _ -> None
  in
  { code; out; err }
