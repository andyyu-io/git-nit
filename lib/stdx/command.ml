type output = { code : int option; out : string; err : string }

let read_all source =
  Eio.Buf_read.parse_exn ~max_size:max_int Eio.Buf_read.take_all source

(* Writes all of a command's input. One that exits without reading it all closes
   the pipe, and its exit code and what it printed say why. *)
let write_all sink text =
  (try Eio.Flow.copy_string text sink
   with Eio.Io (Eio.Net.E (Connection_reset _), _) -> ());
  Eio.Flow.close sink

let run ?stdin proc args =
  Eio.Switch.run @@ fun sw ->
  let out_r, out_w = Eio.Process.pipe ~sw proc in
  let err_r, err_w = Eio.Process.pipe ~sw proc in
  let input =
    stdin |> Option.map (fun text -> (text, Eio.Process.pipe ~sw proc))
  in
  let child =
    Eio.Process.spawn ~sw proc
      ?stdin:(Option.map (fun (_, (in_r, _)) -> in_r) input)
      ~stdout:out_w ~stderr:err_w args
  in
  Eio.Flow.close out_w;
  Eio.Flow.close err_w;
  Option.iter (fun (_, (in_r, _)) -> Eio.Flow.close in_r) input;
  let open Concurrently in
  let+ out = fun () -> read_all out_r
  and+ err = fun () -> read_all err_r
  and+ () =
   fun () -> Option.iter (fun (text, (_, in_w)) -> write_all in_w text) input
  in
  let code =
    match Eio.Process.await child with
    | `Exited n -> Some n
    | `Signaled _ -> None
  in
  { code; out; err }
