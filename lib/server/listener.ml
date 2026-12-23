open Model
open Review
open Types

let port socket =
  match Eio.Net.listening_addr socket with
  | `Tcp (_, port) -> port
  | `Unix path ->
      Format.kasprintf invalid_arg "Listener.port: a Unix socket, %s" path

let url_at port = Format.asprintf "http://127.0.0.1:%a/" Port.pp port
let url socket = url_at (port socket)

let port_field =
  Logging.field "port" ~doc:"The port a log is about." @@ fun (p : Port.t) ->
  `Int p

(* How long a second [serve] waits for whatever holds its port to answer. *)
let probe_seconds = 2.0

(* The repository a git-nit server on [port] serves, if what listens there
   answers [/api/repository] in time. *)
let served_at net clock port =
  let uri = Uri.of_string (Format.asprintf "%sapi/repository" (url_at port)) in
  let ask () =
    Eio.Switch.run (fun sw ->
        let client = Cohttp_eio.Client.make ~https:None net in
        let response, body = Cohttp_eio.Client.get client ~sw uri in
        match Http.Response.status response with
        | `OK ->
            Some
              (Api_j.repository_of_string
                 (Eio.Buf_read.(parse_exn take_all) body ~max_size:(64 * 1024)))
        | _ -> None)
  in
  match Eio.Time.with_timeout clock probe_seconds (fun () -> Ok (ask ())) with
  | Ok answer -> answer
  | Error `Timeout -> None
  | exception
      (( Eio.Io _ | Failure _ | End_of_file | Eio.Buf_read.Buffer_limit_exceeded
       | Yojson.Json_error _ | Atdgen_runtime.Oj_run.Error _ ) as e) ->
      Log.info (fun m ->
          m "what holds the port isn't git nit serve"
            ~tags:Logs.Tag.(empty |> add port_field port |> add Logging.error e));
      None

type 'tag bound =
  | Listening of 'tag Eio.Net.listening_socket_ty Eio.Resource.t
  | Served_already of string

(* What to do when [port] is taken: show the server there if it serves this
   repository. *)
let taken net clock session port =
  match served_at net clock port with
  | Some (served : repository)
    when String.equal served.common_dir (Repository.describe session).common_dir
    ->
      Served_already (url_at port)
  | Some _ | None -> Error.fail (Port_in_use port)

let bind ~sw net port =
  Eio.Net.listen ~sw ~backlog:128 ~reuse_addr:true net
    (`Tcp (Eio.Net.Ipaddr.V4.loopback, port))

let listen_free ~sw net = bind ~sw net 0

let listen ~sw net ~clock session port =
  match bind ~sw net port with
  | socket -> Listening socket
  | exception Eio.Io (Eio.Exn.X (Eio_unix.Unix_error (EADDRINUSE, _, _)), _) ->
      taken net clock session port
