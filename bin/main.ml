open Cmdliner
open Model
open Review
open Types
module Log = (val Logging.source "git-nit.cli" ~doc:"The git-nit command")

let version_field = Logging.string "version" ~doc:"What git-nit was built from."
let exit_code_field = Logging.int "exit_code" ~doc:"The command's exit code."
let url_field = Logging.string "url" ~doc:"The URL a log is about."
let version_text = Option.value Built_from.v ~default:"unknown"

(* The exit code of an operation, printing its failure. *)
let exit_code format f =
  match f () with
  | () -> 0
  | exception Error.Error e ->
      Output.print_error format e;
      1

let guard format f =
  let elapsed = Logging.stopwatch () in
  Log.debug (fun m ->
      m "started" ~tags:Logs.Tag.(empty |> add version_field version_text));
  let code = exit_code format f in
  Log.debug (fun m ->
      m "finished"
        ~tags:
          Logs.Tag.(
            empty |> add exit_code_field code
            |> add Logging.duration (elapsed ())));
  code

let with_env stdenv identity f =
  let actor = match identity with Ok i -> i | Error e -> Error.fail e in
  Core.with_env stdenv ~last_migration:Frozen ~dir:(Sys.getcwd ()) ~actor f

(* Runs an operation, which prints with the function it is given, as the caller
   in the working directory; the exit code. *)
let run_printing output identity f format =
  guard format (fun () ->
      Eio_main.run (fun stdenv ->
          with_env stdenv identity (f stdenv (Output.print format output))))

(* Runs an operation and prints its result. *)
let run output identity f =
  run_printing output identity (fun _ print env -> print (f env))

let identity =
  let named =
    Arg.(
      value
      & opt (some string) None
      & info [ "as" ] ~docv:"NAME"
          ~env:(Cmd.Env.info "GIT_NIT_AUTHOR")
          ~doc:
            "Act as $(docv), rather than as user.name from git config. An \
             agent must give its name.")
  in
  let agent =
    Arg.(
      value & flag
      & info [ "agent" ]
          ~env:(Cmd.Env.info "GIT_NIT_AGENT")
          ~doc:
            "Act as an agent rather than a person. Needs --as or \
             GIT_NIT_AUTHOR: an agent can't act as user.name from git config. \
             A name keeps the kind it first acted as.")
  in
  Term.(
    const (fun named agent : (Identity.t, Error.t) result ->
        let kind : Author_kind.t = if agent then `Agent else `Person in
        match (named, kind) with
        | Some name, (`Person | `Agent) ->
            Ok (Named { name = Author.of_string name; kind })
        | None, `Person -> Ok Git_user
        | None, `Agent -> Error Agent_needs_name)
    $ named $ agent)

let pos_int n docv = Arg.(required & pos n (some int) None & info [] ~docv)
let review = Term.(const Review_id.of_int $ pos_int 0 "REVIEW")
let thread = Term.(const Thread_no.of_int $ pos_int 1 "THREAD")
let entry = Term.(const Draft_entry_id.of_int $ pos_int 1 "ENTRY")

let message =
  Arg.(
    value
    & opt (some string) None
    & info [ "m"; "message" ] ~docv:"BODY" ~doc:"The text, as markdown.")

let message_file =
  Arg.(
    value
    & opt (some file) None
    & info [ "F"; "file" ] ~docv:"FILE"
        ~doc:"Read the text from $(docv), or from stdin when it is $(b,-).")

let read_file = function
  | "-" -> In_channel.input_all stdin
  | path -> In_channel.with_open_bin path In_channel.input_all

let body =
  Term.(
    ret
      (const (fun text path ->
           match (text, path) with
           | Some _, Some _ ->
               `Error (true, "give the text with -m or -F, not both")
           | Some text, None -> `Ok (Some text)
           | None, Some path -> `Ok (Some (read_file path))
           | None, None -> `Ok None)
      $ message $ message_file))

let required_body =
  Term.(
    ret
      (const (function
         | Some body -> `Ok body
         | None -> `Error (true, "the text is required: give -m or -F"))
      $ body))

let suggestion =
  Arg.(
    value
    & opt (some string) None
    & info [ "suggestion" ] ~docv:"TEXT" ~doc:"Replacement text for the lines.")

let choice all to_string = Arg.enum (List.map (fun v -> (to_string v, v)) all)

let state_filter all to_string =
  Arg.(
    value
    & opt (some (choice all to_string)) None
    & info [ "state" ] ~docv:"STATE" ~doc:"Only those in $(docv).")

let parse_lines s : Line_range.t option =
  match List.map int_of_string_opt (String.split_on_char '-' s) with
  | [ Some n ] -> Some { first = n; last = n }
  | [ Some first; Some last ] -> Some { first; last }
  | _ -> None

let lines =
  Arg.conv' ~docv:"LINES"
    ( (fun s ->
        match parse_lines s with
        | Some l -> Ok l
        | None ->
            Error
              (Format.asprintf "%S is not a line or a range of lines (N or N-M)"
                 s)),
      Line_range.pp )

(* A command, whose term runs it once logging is set up. *)
let logged name doc term =
  Cmd.v (Cmd.info name ~doc)
    Term.(
      const (fun () run -> run ()) $ Log_options.setup ~env:"GIT_NIT_LOG" $ term)

(* A command whose result is printed in the format asked for: its term runs it,
   given the format. *)
let cmd name doc term =
  logged name doc
    Term.(const (fun format run () -> run format) $ Output.format $ term)

let request =
  let title =
    Arg.(required & pos 0 (some string) None & info [] ~docv:"TITLE")
  in
  let base =
    Arg.(
      value
      & opt string Core.default_base
      & info [ "base" ] ~docv:"BRANCH" ~doc:"The branch it would merge into.")
  in
  let head =
    Arg.(
      value
      & opt (some string) None
      & info [ "head" ] ~docv:"BRANCH"
          ~doc:"The branch to review, rather than the one checked out.")
  in
  cmd "request" "Open a review of a branch, by default the one checked out."
    Term.(
      const (fun who title body base head ->
          run Output.review who (fun env ->
              Core.request env ?head ~title
                ~body:(Option.value body ~default:"")
                ~base ()))
      $ identity $ title $ body $ base $ head)

let list =
  cmd "list" "List the repository's reviews."
    Term.(
      const (fun who state ->
          run Output.reviews who (fun env -> Core.list env state))
      $ identity
      $ state_filter Review_state_kind.all Review_state_kind.to_string)

let show =
  cmd "show" "Show a review with its batches and threads."
    Term.(
      const (fun who rid ->
          run Output.review_detail who (fun env -> Core.show env rid))
      $ identity $ review)

let threads =
  cmd "threads" "List a review's threads."
    Term.(
      const (fun who rid state ->
          run Output.threads who (fun env -> Core.threads env rid state))
      $ identity $ review
      $ state_filter Thread_state.all Thread_state.to_string)

let draft =
  cmd "draft" "Show your draft on a review."
    Term.(
      const (fun who rid ->
          run Output.draft who (fun env -> Core.draft env rid))
      $ identity $ review)

let comment =
  let path = Arg.(required & pos 1 (some string) None & info [] ~docv:"PATH") in
  let range =
    Arg.(required & pos 2 (some lines) None & info [] ~docv:"LINES")
  in
  let side =
    Arg.(
      value
      & opt (choice Side.all Side.to_string) `New
      & info [ "side" ] ~docv:"SIDE" ~doc:"Which side of the diff.")
  in
  cmd "comment" "Draft a thread on lines of the latest patchset."
    Term.(
      const (fun who rid path lines body side suggestion ->
          run Output.draft_entry who (fun env ->
              Core.comment env rid { path; side; lines; body; suggestion }))
      $ identity $ review $ path $ range $ required_body $ side $ suggestion)

let reply =
  cmd "reply" "Draft a comment on a thread."
    Term.(
      const (fun who rid tn body suggestion ->
          run Output.draft_entry who (fun env ->
              Core.reply env rid tn ~body ~suggestion))
      $ identity $ review $ thread $ required_body $ suggestion)

(* A command that drafts moving a thread to [state]. *)
let state_command name doc state =
  cmd name doc
    Term.(
      const (fun who rid tn body ->
          run Output.draft_entry who (fun env ->
              Core.set_state env rid tn state ~body))
      $ identity $ review $ thread $ body)

let addressed =
  state_command "addressed" "Draft marking a thread addressed. Author only."
    `Addressed

let resolve =
  state_command "resolve" "Draft resolving a thread. Reviewer only." `Resolved

let reopen =
  state_command "reopen" "Draft reopening a thread. Reviewer only." `Open

let edit =
  cmd "edit" "Replace the text of an entry in your draft."
    Term.(
      const (fun who rid e body ->
          run Output.draft_entry who (fun env -> Core.edit env rid e ~body))
      $ identity $ review $ entry $ required_body)

let discard =
  cmd "discard" "Remove an entry from your draft."
    Term.(
      const (fun who rid e ->
          run Output.draft who (fun env -> Core.discard env rid e))
      $ identity $ review $ entry)

let submit =
  let verdict =
    Arg.(
      value
      & opt (choice Verdict.all Verdict.to_string) `Comment
      & info [ "verdict" ] ~docv:"VERDICT"
          ~doc:"What the batch says about the review as a whole.")
  in
  cmd "submit" "Publish your draft as one batch."
    Term.(
      const (fun who rid verdict body ->
          run Output.submitted who (fun env ->
              Core.submit env rid verdict ~body))
      $ identity $ review $ verdict $ body)

let close =
  cmd "close" "Close a review, as its author or a reviewer."
    Term.(
      const (fun who rid ->
          run Output.review who (fun env -> Core.close env rid))
      $ identity $ review)

let watch =
  let once =
    Arg.(
      value & flag
      & info [ "once" ]
          ~doc:"Print the events waiting, or wait for one, then exit.")
  in
  cmd "watch" "Print what others publish on a review, as it happens."
    Term.(
      const (fun who rid once ->
          let mode : Core.watch_mode = if once then Once else Follow in
          run_printing Output.event who (fun _ print env ->
              Core.watch env rid mode print))
      $ identity $ review $ once)

(* A command that says whether the project's index command may run, and prints
   what that covered. *)
let index_approval name doc ~approved =
  cmd name doc
    Term.(
      const (fun who ->
          run Output.index_approval who (fun env : Text.index_approval ->
              let command = Core.approve_index_command env ~approved in
              { command; approved }))
      $ identity)

let allow =
  index_approval "allow" "Let the command in .git-nit index this repository."
    ~approved:true

let deny =
  index_approval "deny"
    "Don't run the command in .git-nit, and don't warn about it."
    ~approved:false

let index =
  cmd "index"
    "Run the command in .git-nit and store the SCIP files it writes to \
     \\$SCIP_OUTDIR as the index of the commit checked out."
    Term.(
      const (fun who ->
          run_printing Output.indexed who (fun stdenv print env ->
              print
                (Core.index env
                   (Core.require_index_command env)
                   ~log:(Eio.Stdenv.stderr stdenv))))
      $ identity)

(* The command that opens a URL in the browser here. *)
let browser_command proc =
  match
    String.trim
      (Eio.Process.parse_out proc Eio.Buf_read.take_all [ "uname"; "-s" ])
  with
  | "Darwin" -> "open"
  | _ -> "xdg-open"

(* Opens [url] in the browser, writing what the command prints to [out] so
   stdout has only what we print. A failure is logged, not raised. *)
let open_browser proc ~out url =
  try Eio.Process.run proc ~stdout:out [ browser_command proc; url ]
  with Eio.Io _ as e ->
    Log.warn (fun m ->
        m "couldn't open the browser"
          ~tags:Logs.Tag.(empty |> add url_field url |> add Logging.error e))

(* A socket on the port given, else the one git config stores, else a free
   one, which it then stores; or the URL of this repository's server already
   on the port. *)
let listen ~sw ~clock net env given =
  match (given, Core.stored_port env) with
  | Some port, _ | None, Some port -> Server.listen ~sw net ~clock env port
  | None, None ->
      let socket = Server.listen_free ~sw net in
      Core.store_port env (Server.port socket);
      Listening socket

(* Prints where the web UI is and opens the browser there, unless [no_open]. *)
let announce stdenv ~print ~no_open url =
  print ({ url } : serving);
  if not no_open then
    open_browser
      (Eio.Stdenv.process_mgr stdenv)
      ~out:(Eio.Stdenv.stderr stdenv) url

let log_serving message url =
  Log.info (fun m -> m "%s" message ~tags:Logs.Tag.(empty |> add url_field url))

let serve_on stdenv env ~print ~sw ~keymap ~themes ~auto_index ~poll_seconds
    ~no_open socket =
  let clock = Eio.Stdenv.clock stdenv in
  log_serving "serving the web UI" (Server.url socket);
  Eio.Fiber.fork ~sw (fun () ->
      announce stdenv ~print ~no_open (Server.url socket));
  Eio.Fiber.fork_daemon ~sw (fun () ->
      Auto_index.run auto_index stdenv ~poll_seconds);
  Server.run env ~clock ~auto_index ~keymap ~themes socket

let serve =
  let port =
    let port_conv =
      Arg.conv' ~docv:"PORT"
        ( (fun s ->
            match Port.of_string s with
            | Some p -> Ok p
            | None ->
                Error (Format.asprintf "%S isn't a port from 1 to 65535" s)),
          Port.pp )
    in
    Arg.(
      value
      & opt (some port_conv) None
      & info [ "port" ] ~docv:"PORT"
          ~doc:
            "The port on 127.0.0.1 to listen on, rather than git config's \
             nit.port. With neither, any free port, which is then set as \
             nit.port in the repository's config for next time.")
  in
  let no_open =
    Arg.(
      value & flag
      & info [ "no-open" ] ~doc:"Don't open the browser at the URL.")
  in
  let poll_seconds =
    let positive =
      Arg.conv' ~docv:"SECONDS"
        ( (fun s ->
            match float_of_string_opt s with
            | Some seconds when seconds > 0. && Float.is_finite seconds ->
                Ok seconds
            | Some _ | None ->
                Error
                  (Format.asprintf "%a isn't a number of seconds over 0"
                     Code.string s)),
          Format.pp_print_float )
    in
    Arg.(
      value
      & opt positive Auto_index.default_poll_seconds
      & info [ "index-poll" ] ~docs:Manpage.s_none
          ~doc:"How often to check for commits to index. For tests.")
  in
  cmd "serve"
    "Serve the web UI and its API on localhost, print its URL and open the \
     browser there."
    Term.(
      const (fun who port no_open poll_seconds ->
          Printexc.record_backtrace true;
          run_printing Output.serving who (fun stdenv print env ->
              let keymap = Core.keymap env in
              let themes = Core.themes env in
              let auto_index = Auto_index.create env in
              Eio.Switch.run (fun sw ->
                  match
                    listen ~sw ~clock:(Eio.Stdenv.clock stdenv)
                      (Eio.Stdenv.net stdenv) env port
                  with
                  | Listening socket ->
                      serve_on stdenv env ~print ~sw ~keymap ~themes ~auto_index
                        ~poll_seconds ~no_open socket
                  | Served_already url ->
                      log_serving "already served by another process" url;
                      announce stdenv ~print ~no_open url)))
      $ identity $ port $ no_open $ poll_seconds)

let version =
  logged "version"
    "Print the version git-nit was built from, as git describe prints it."
    Term.(
      const (fun () ->
          print_endline version_text;
          0))

let () =
  exit
    (Cmd.eval'
       (Cmd.group
          (Cmd.info "git-nit"
             ~doc:"Local code review between people and agents."
             ~man:
               [
                 `S Manpage.s_description;
                 `P
                   "To work on a repository in another directory, give git its \
                    own $(b,-C) before $(b,nit): $(b,git -C) $(i,DIR) $(b,nit \
                    list). A file given with $(b,-F) is then read relative to \
                    $(i,DIR).";
               ])
          [
            request;
            list;
            show;
            threads;
            draft;
            comment;
            reply;
            addressed;
            resolve;
            reopen;
            edit;
            discard;
            submit;
            close;
            watch;
            allow;
            deny;
            index;
            serve;
            version;
          ]))
