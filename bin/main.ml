open Cmdliner
open Model
open Review
open Types
module Log = (val Logging.source "git-nit.cli" ~doc:"The git-nit command")

let version_field = Logging.string "version" ~doc:"What git-nit was built from."
let exit_code_field = Logging.int "exit_code" ~doc:"The command's exit code."
let url_field = Logging.string "url" ~doc:"The URL a log is about."
let version_text = Option.value Built_from.v ~default:"unknown"

(* What a shell gives for a command that SIGPIPE ended, which Eio ignores. *)
let closed_pipe_code = 141

(* The exit code of an operation, printing its failure. *)
let exit_code stdenv format f =
  try
    match f () with
    | () -> 0
    | exception Error.Error e ->
        Output.print_error stdenv format e;
        1
  with Output.Closed_pipe -> closed_pipe_code

let guard stdenv format f =
  let elapsed = Logging.stopwatch () in
  Log.debug (fun m -> m "started" [ version_field version_text ]);
  let code = exit_code stdenv format f in
  Log.debug (fun m ->
      m "finished" [ exit_code_field code; Logging.duration (elapsed ()) ]);
  code

let with_session stdenv identity f =
  let actor = match identity with Ok i -> i | Error e -> Error.fail e in
  Session.with_open stdenv ~dir:Path.here ~actor f

(* Runs an operation, which prints with the function it is given, as the caller
   in the working directory; the exit code. *)
let run_printing output identity f format =
  Eio_main.run @@ fun stdenv ->
  guard stdenv format @@ fun () ->
  with_session stdenv identity (f stdenv (Output.print stdenv format output))

(* Runs an operation and prints its result. *)
let run output identity f =
  run_printing output identity (fun _ print session -> print (f session))

(* The same for an operation that takes a text, which [read] gets. *)
let run_reading output identity read f =
  run_printing output identity @@ fun stdenv print session ->
  print (f session (read stdenv))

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

let read_file name (stdenv : Eio_unix.Stdenv.base) =
  match name with
  | "-" -> Eio.Flow.read_all (Eio.Stdenv.stdin stdenv)
  | path -> Fs.read (Eio.Stdenv.fs stdenv) (Path.of_string path)

(* What reads the text, if one is given: files are read once Eio runs. *)
let body =
  Term.(
    ret
      (const (fun text path ->
           match (text, path) with
           | Some _, Some _ ->
               `Error (true, "give the text with -m or -F, not both")
           | Some text, None -> `Ok (Some (fun _ -> text))
           | None, Some path -> `Ok (Some (read_file path))
           | None, None -> `Ok None)
      $ message $ message_file))

let optional_body =
  Term.(
    const (fun read stdenv -> Option.map (fun read -> read stdenv) read) $ body)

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

let choice all to_string =
  all |> List.map (fun v -> (to_string v, v)) |> Arg.enum

let state_filter all to_string =
  Arg.(
    value
    & opt (some (choice all to_string)) None
    & info [ "state" ] ~docv:"STATE" ~doc:"Only those in $(docv).")

let parse_ordinal of_one_based s =
  Option.bind (int_of_string_opt s) of_one_based

let parse_lines s : Line_range.t option =
  let line = parse_ordinal Line.of_one_based in
  match String.split_on_char '-' s |> List.map line with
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
              (Format.asprintf
                 "%S is not a line or a range of lines (N or N-M, counting \
                  from 1)"
                 s)),
      Line_range.pp )

let event_filter = Arg.conv' ~docv:"QUERY" (Event_filter.parse, Event_filter.pp)

(* A command, whose term runs it once logging is set up. *)
let logged name doc term =
  Cmd.v (Cmd.info name ~doc)
    Term.(
      const (fun () run -> run ()) $ Log_options.setup ~env:"GIT_NIT_LOG" $ term)

(* A command whose result is printed in the format asked for: its term runs it,
   given the format. *)
let cmd ?(format = Output.format) name doc term =
  logged name doc Term.(const (fun format run () -> run format) $ format $ term)

let request =
  let title =
    Arg.(required & pos 0 (some string) None & info [] ~docv:"TITLE")
  in
  let base =
    Arg.(
      value
      & opt (some string) None
      & info [ "base" ] ~docv:"BRANCH"
          ~doc:
            "The branch it would merge into: by default the one \
             $(b,refs/remotes/origin/HEAD) names, or $(b,main) if it isn't \
             set.")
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
          run_reading Output.review who body @@ fun session body ->
          Reviews.request session ?head ?base ~title
            ~body:(Option.value body ~default:"")
            ())
      $ identity $ title $ optional_body $ base $ head)

let positive =
  let parse s =
    match int_of_string_opt s with
    | Some n when n >= 1 -> Ok n
    | Some _ | None ->
        Error (Format.asprintf "%S is not a whole number above 0" s)
  in
  Arg.conv' ~docv:"N" (parse, Format.pp_print_int)

let limit =
  Arg.(
    value
    & opt (some positive) None
    & info [ "limit" ] ~docv:"N" ~doc:"Only the first $(docv), rather than all.")

let review_order =
  let default = Review_order.default in
  let sort =
    Arg.(
      value
      & opt (choice Review_sort.all Review_sort.to_string) default.sort
      & info [ "sort" ] ~docv:"SORT"
          ~doc:
            "Order by when they were requested ($(b,created)) or by their last \
             snapshot, batch or closing ($(b,updated)).")
  in
  let direction =
    Arg.(
      value
      & opt (choice Direction.all Direction.to_string) default.direction
      & info [ "direction" ] ~docv:"DIRECTION"
          ~doc:"Newest first ($(b,desc)) or oldest first ($(b,asc)).")
  in
  Term.(
    const (fun sort direction : Review_order.t -> { sort; direction })
    $ sort $ direction)

let latest_verdict =
  Arg.(
    value
    & opt (some (choice Latest_verdict.all Latest_verdict.to_string)) None
    & info [ "verdict" ] ~docv:"VERDICT"
        ~doc:
          "Only those whose latest verdict is $(docv), or that have none yet \
           ($(b,none)).")

let list_reviews =
  cmd "list" "List the repository's reviews."
    Term.(
      const (fun who state latest_verdict order limit ->
          run Output.reviews who @@ fun session ->
          (Reviews.list session ?state ?latest_verdict ~order ?limit ()).reviews)
      $ identity
      $ state_filter Review_state_kind.all Review_state_kind.to_string
      $ latest_verdict $ review_order $ limit)

let show_review =
  cmd "show" "Show a review with its batches and threads."
    Term.(
      const (fun who rid ->
          run Output.review_detail who (fun session -> Reviews.show session rid))
      $ identity $ review)

let list_threads =
  cmd "list" "List a review's threads."
    Term.(
      const (fun who rid state ->
          run Output.threads who @@ fun session ->
          Reviews.threads session rid state)
      $ identity $ review
      $ state_filter Thread_state.all Thread_state.to_string)

let show_thread =
  cmd "show" "Show a thread with its comments."
    Term.(
      const (fun who rid tn ->
          run Output.thread who (fun session -> Reviews.thread session rid tn))
      $ identity $ review $ thread)

let show_draft =
  cmd "show" "Show your draft on a review."
    Term.(
      const (fun who rid ->
          run Output.draft who (fun session -> Drafts.show session rid))
      $ identity $ review)

let start =
  let path =
    Term.(
      const Path.of_string
      $ Arg.(required & pos 1 (some string) None & info [] ~docv:"PATH"))
  in
  let range =
    Arg.(required & pos 2 (some lines) None & info [] ~docv:"LINES")
  in
  let side =
    Arg.(
      value
      & opt (choice Side.all Side.to_string) `New
      & info [ "side" ] ~docv:"SIDE" ~doc:"Which side of the diff.")
  in
  cmd "start" "Draft a thread on lines of the latest snapshot."
    Term.(
      const (fun who rid path lines body side suggestion ->
          run_reading Output.draft_entry who body @@ fun session body ->
          Drafts.comment session rid { path; side; lines; body; suggestion })
      $ identity $ review $ path $ range $ required_body $ side $ suggestion)

let reply =
  cmd "reply" "Draft a comment on a thread."
    Term.(
      const (fun who rid tn body suggestion ->
          run_reading Output.draft_entry who body @@ fun session body ->
          Drafts.reply session rid tn ~body ~suggestion)
      $ identity $ review $ thread $ required_body $ suggestion)

(* A command that drafts moving a thread to [state]. *)
let state_command name doc state =
  cmd name doc
    Term.(
      const (fun who rid tn body ->
          run_reading Output.draft_entry who body @@ fun session body ->
          Drafts.set_state session rid tn state ~body)
      $ identity $ review $ thread $ optional_body)

let address =
  state_command "address" "Draft marking a thread addressed. Author only."
    `Addressed

let resolve =
  state_command "resolve" "Draft resolving a thread. Reviewer only." `Resolved

let reopen =
  state_command "reopen" "Draft reopening a thread. Reviewer only." `Open

let edit =
  cmd "edit" "Replace the text of an entry in your draft."
    Term.(
      const (fun who rid e body ->
          run_reading Output.draft_entry who body @@ fun session body ->
          Drafts.edit session rid e ~body)
      $ identity $ review $ entry $ required_body)

let discard =
  cmd "discard" "Remove an entry from your draft."
    Term.(
      const (fun who rid e ->
          run Output.draft who (fun session -> Drafts.discard session rid e))
      $ identity $ review $ entry)

let submit =
  let verdict =
    Arg.(
      value
      & opt (some (choice Verdict.all Verdict.to_string)) None
      & info [ "verdict" ] ~docv:"VERDICT"
          ~doc:
            "What the batch says about the review as a whole. Reviewers only.")
  in
  cmd "submit" "Publish your draft as one batch."
    Term.(
      const (fun who rid verdict body ->
          run_reading Output.submitted who body @@ fun session body ->
          Drafts.submit session rid verdict ~body)
      $ identity $ review $ verdict $ optional_body)

type 'body review_changes = {
  title : string option;
  body : 'body option;
  base : string option;
}

let edit_review =
  let title =
    Arg.(
      value
      & opt (some string) None
      & info [ "title" ] ~docv:"TITLE" ~doc:"The new title.")
  in
  let base =
    Arg.(
      value
      & opt (some string) None
      & info [ "base" ] ~docv:"BRANCH"
          ~doc:
            "The new base branch. The review's diff compares with it at once, \
             as a new snapshot.")
  in
  let changes =
    Term.(
      ret
        (const (fun title body base ->
             match { title; body; base } with
             | { title = None; body = None; base = None } ->
                 `Error
                   (true, "nothing to change: give --title, --base, -m or -F")
             | { title = Some _; _ }
             | { body = Some _; _ }
             | { base = Some _; _ } ->
                 `Ok { title; body; base })
        $ title $ body $ base))
  in
  cmd "edit"
    "Replace a review's title, description or base branch. Author only."
    Term.(
      const (fun who rid { title; body; base } ->
          let read stdenv = Option.map (fun read -> read stdenv) body in
          run_reading Output.review who read @@ fun session body ->
          Reviews.edit session ?title ?body ?base rid)
      $ identity $ review $ changes)

let close =
  let outcome =
    Arg.(
      required
      & pos 1 (some (choice Review_outcome.all Review_outcome.to_string)) None
      & info [] ~docv:"OUTCOME"
          ~doc:
            "How it ended: $(b,merged) if its branch was merged, or \
             $(b,cancelled) if it won't be.")
  in
  cmd "close" "Close a review, as its author or a reviewer."
    Term.(
      const (fun who rid outcome ->
          run Output.review who (fun session ->
              Reviews.close session rid outcome))
      $ identity $ review $ outcome)

let watch =
  let once =
    Arg.(
      value & flag
      & info [ "once" ]
          ~doc:"Print the events waiting, or wait for one, then exit.")
  in
  let filter =
    Arg.(
      value
      & opt event_filter Event_filter.everything
      & info [ "F"; "filter" ] ~docv:"QUERY"
          ~doc:
            "Print only the events that pass $(docv), and skip the others for \
             good. It is on an event's JSON, in query-json's language, which \
             is close to jq's: $(b,.kind != \"resolved\"). Write $(b,.field?) \
             for a field that not every event has.")
  in
  cmd "watch" "Print what others publish on a review, as it happens."
    Term.(
      const (fun who rid once filter ->
          let mode : Events.mode = if once then Once else Follow in
          run_printing Output.watch_event who @@ fun _ print session ->
          Events.watch ~filter session rid mode print)
      $ identity $ review $ once $ filter)

(* A command that says whether the project's index command may run, and prints
   what that covered. *)
let index_approval name doc ~approved =
  cmd name doc
    Term.(
      const (fun who ->
          run Output.index_approval who @@ fun session : Text.index_approval ->
          let command = Indexes.approve_command session ~approved in
          { command; approved })
      $ identity)

let allow =
  index_approval "allow" "Let the command in .git-nit index this repository."
    ~approved:true

let deny =
  index_approval "deny"
    "Don't run the command in .git-nit, and don't warn about it."
    ~approved:false

let index_command session command : Text.index_command =
  { command; permission = Indexes.permission session command }

let index_show =
  cmd "show"
    "Show the command that indexes this repository, where it is set and \
     whether it may run."
    Term.(
      const (fun who ->
          run Output.index_command who @@ fun session ->
          Indexes.require_command session |> index_command session)
      $ identity)

let index_setup =
  let apply =
    Arg.(
      value & flag
      & info [ "apply" ]
          ~doc:"Set the command in git config, rather than print how to.")
  in
  cmd "setup" ~format:Output.format_of_shell_command
    "Print a git config command that sets nit.index-command to index the \
     projects found in this repository. It changes nothing itself without \
     $(b,--apply)."
    Term.(
      const (fun who apply format ->
          if apply then
            run Output.index_command who
              (fun session ->
                Indexes.suggest_command session
                |> Indexes.apply_setup session
                |> index_command session)
              format
          else
            run_printing Output.index_setup who
              (fun stdenv print session ->
                Indexes.suggest_command session |> print;
                Output.print_note stdenv format
                  "nothing is set yet; to set it, run `git nit index setup \
                   --apply`")
              format)
      $ identity $ apply)

let index_run =
  cmd "run"
    "Run the command in .git-nit or, without that file, git config's \
     nit.index-command, and store the SCIP files it writes to \\$SCIP_OUTDIR \
     as the index of the commit checked out. Then delete the indexes of \
     commits that are neither checked out nor in an open review."
    Term.(
      const (fun who ->
          run_printing Output.indexed who @@ fun stdenv print session ->
          let command = Indexes.require_command session in
          Indexes.run session command ~log:(Eio.Stdenv.stderr stdenv) |> print;
          Indexes.delete_unused session)
      $ identity)

type place = { path : Path.t; position : code_position }

let parse_place s =
  match String.split_on_char ':' s |> List.rev with
  | character :: line :: (_ :: _ as path) -> (
      let path = List.rev path |> String.concat ":" in
      match
        ( path,
          parse_ordinal Line.of_one_based line,
          parse_ordinal Col.of_one_based character )
      with
      | "", _, _ -> None
      | _, Some line, Some character ->
          Some { path = Path.of_string path; position = { line; character } }
      | _, _, _ -> None)
  | _ -> None

let pp_place ppf { path; position = { line; character } } =
  Format.fprintf ppf "%a:%a:%a" Path.pp path Line.pp line Col.pp character

let place =
  let parse s =
    parse_place s
    |> Option.to_result
         ~none:
           (Format.asprintf
              "%S is not a position in a file (PATH:LINE:COL, counting from 1)"
              s)
  in
  Arg.(
    required
    & pos 0 (some (conv' ~docv:"PATH:LINE:COL" (parse, pp_place))) None
    & info [] ~docv:"PATH:LINE:COL"
        ~doc:
          "Where the name is in the commit checked out: a path from the \
           repository's root, a line and a column, both from 1.")

let position_encoding =
  Arg.(
    value
    & opt
        (choice Position_encoding.all Position_encoding.to_string)
        Position_encoding.Utf16
    & info [ "position-encoding" ] ~docv:"ENCODING"
        ~doc:
          "What columns count, in $(i,PATH:LINE:COL) and in the result: \
           $(b,utf-8) for bytes, $(b,utf-16) for UTF-16 code units, or \
           $(b,utf-32) for characters. They differ only after a character that \
           isn't ASCII.")

(* A command that asks the index of the commit checked out about a name. *)
let index_lookup output name doc look =
  cmd name doc
    Term.(
      const (fun who encoding { path; position } ->
          run output who @@ fun session ->
          look session (Repository.head session) ~encoding ~path position)
      $ identity $ position_encoding $ place)

let locate_doc : Symbol_query.t -> string = function
  | Definition -> "Find where the name at a position is defined."
  | Declaration -> "Find where the name at a position is declared."
  | References -> "Find the uses of the name at a position."
  | Implementation -> "Find what implements the name at a position."

let locate query =
  index_lookup Output.locations
    (Symbol_query.to_string query)
    (locate_doc query)
  @@ fun session commit -> Indexes.locate session commit query

let hover =
  index_lookup Output.hover "hover"
    "Show the signature and documentation of the name at a position."
    Indexes.hover

(* The commands that act on one kind of thing. *)
let resource name doc commands = Cmd.group (Cmd.info name ~doc) commands

let review_commands =
  resource "review" "Request, read, edit, watch and close reviews."
    [ request; list_reviews; show_review; edit_review; watch; close ]

let thread_commands =
  resource "thread"
    "Read a review's threads, and draft new ones, replies and changes of state."
    [ list_threads; show_thread; start; reply; address; resolve; reopen ]

let draft_commands =
  resource "draft" "Show, change and publish your draft on a review."
    [ show_draft; edit; discard; submit ]

let index_commands =
  resource "index" "Index the code, and look names up in the index."
    ([ index_show; index_setup; index_run; allow; deny ]
    @ List.map locate Symbol_query.all
    @ [ hover ])

(* The command that opens a URL in the browser here. *)
let browser_command proc =
  match
    Eio.Process.parse_out proc Eio.Buf_read.take_all [ "uname"; "-s" ]
    |> String.trim
  with
  | "Darwin" -> "open"
  | _ -> "xdg-open"

(* Opens [url] in the browser, writing what the command prints to [out] so
   stdout has only what we print. A failure is logged, not raised. *)
let open_browser proc ~out url =
  try Eio.Process.run proc ~stdout:out [ browser_command proc; url ]
  with Eio.Io _ as e ->
    Log.warn @@ fun m ->
    m "couldn't open the browser" [ url_field url; Logging.error e ]

(* A socket on the port given, else the one git config stores, else a free
   one, which it then stores; or the URL of this repository's server already
   on the port. *)
let listen ~sw ~clock net session given =
  match (given, Settings.stored_port session) with
  | Some port, _ | None, Some port ->
      Server.Listener.listen ~sw net ~clock session port
  | None, None ->
      let socket = Server.Listener.listen_free ~sw net in
      Settings.store_port session (Server.Listener.port socket);
      Listening socket

(* Prints where the web UI is and opens the browser there, unless [no_open]. *)
let announce stdenv ~print ~no_open url =
  print ({ url } : serving);
  if not no_open then
    open_browser
      (Eio.Stdenv.process_mgr stdenv)
      ~out:(Eio.Stdenv.stderr stdenv) url

let log_serving message url = Log.info (fun m -> m message [ url_field url ])

let serve_on stdenv session ~print ~sw ~keymap ~themes ~auto_index ~poll_seconds
    ~no_open socket =
  let clock = Eio.Stdenv.clock stdenv in
  log_serving "serving the web UI" (Server.Listener.url socket);
  Eio.Fiber.fork ~sw (fun () ->
      announce stdenv ~print ~no_open (Server.Listener.url socket));
  Eio.Fiber.fork_daemon ~sw (fun () ->
      Auto_index.run auto_index stdenv ~poll_seconds);
  Server.run session ~clock ~auto_index ~keymap ~themes socket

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
          run_printing Output.serving who @@ fun stdenv print session ->
          let keymap = Settings.keymap session in
          let themes = Settings.themes session in
          let auto_index = Auto_index.create session in
          Eio.Switch.run @@ fun sw ->
          match
            listen ~sw ~clock:(Eio.Stdenv.clock stdenv) (Eio.Stdenv.net stdenv)
              session port
          with
          | Listening socket ->
              serve_on stdenv session ~print ~sw ~keymap ~themes ~auto_index
                ~poll_seconds ~no_open socket
          | Served_already url ->
              log_serving "already served by another process" url;
              announce stdenv ~print ~no_open url)
      $ identity $ port $ no_open $ poll_seconds)

let version =
  logged "version"
    "Print the version git-nit was built from, as git describe prints it."
    Term.(
      const @@ fun () ->
      Eio_main.run @@ fun stdenv ->
      exit_code stdenv Text @@ fun () ->
      Output.print_line (Eio.Stdenv.stdout stdenv) version_text)

let skill =
  logged "skill"
    "Print a skill, as a SKILL.md, that teaches an agent to use git-nit."
    Term.(
      const @@ fun () ->
      Eio_main.run @@ fun stdenv ->
      exit_code stdenv Text @@ fun () ->
      Output.print_line (Eio.Stdenv.stdout stdenv) (String.trim Skill.text))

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
                    review list). A file given with $(b,-F) is then read \
                    relative to $(i,DIR).";
               ])
          [
            review_commands;
            thread_commands;
            draft_commands;
            index_commands;
            serve;
            skill;
            version;
          ]))
