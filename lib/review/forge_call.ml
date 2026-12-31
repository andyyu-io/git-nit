open Model

let within cx ~seconds f =
  match
    Eio.Time.with_timeout (Context.clock cx) (float_of_int seconds) @@ fun () ->
    Ok (f ())
  with
  | Ok answer -> answer
  | Error `Timeout -> Error.fail (Forge_timed_out seconds)

let ask cx forge f =
  let proc = Eio.Stdenv.process_mgr (Context.stdenv cx) in
  let dir = Git.root (Context.repo cx) in
  within cx ~seconds:120 @@ fun () -> f (Forge.provider forge) proc ~dir

let fetch cx f = within cx ~seconds:600 f
