(* Every way a request can break a rule. Operations raise [Error]. *)

open Types

(* Actions limited to one role. *)
type action =
  | Address_thread
  | Resolve_thread
  | Reopen_thread
  | Approve
  | Request_changes
  | Edit_description

(* What is wrong with the key a git config setting binds. *)
type key_problem =
  | No_key  (** The setting has no value. *)
  | Unknown_modifier of string  (** What stands before a [+]. *)
  | Unknown_key of string
      (** What follows the modifiers: neither one character nor a key's name. *)
  | Shift_with_character of string
      (** Shift with a character key, which says itself whether it needs shift:
          [J] rather than [shift+j]. *)

(* How a language server let us down. *)
type server_problem =
  | Not_started of exn
  | Exited  (** While we waited for its answer. *)
  | No_answer
  | Refused of string  (** A request it must answer; its own message. *)
  | Unexpected_answer of string  (** What was wrong with it. *)
  | No_semantic_tokens
  | No_utf8_positions
  | No_definitions  (** In the whole project: it probably isn't built. *)

(* How the index command ended when it failed. *)
type command_end = Exited of int | Signaled of int

(* What is wrong with a SCIP file. Paths are from its own root. *)
type scip_problem =
  | Not_scip of exn  (** The decoder's error. *)
  | Outside_repository of string
      (** Its root, which isn't in the repository. *)
  | Malformed_range of Path.t  (** In this document. *)
  | Outside_document of Path.t * Line.t
      (** A position that isn't in this document, on this line. *)

type t =
  | Review_not_found of Review_id.t
  | Thread_not_found of Review_id.t * Thread_no.t
  | Draft_entry_not_found of Review_id.t * Draft_entry_id.t
  | Review_closed of Review_id.t
  | Open_review_exists of string * Review_id.t
  | Author_only of action
  | Reviewer_only of action
  | Invalid_thread_transition of Thread_no.t * Thread_state.t * Thread_state.t
  | Nothing_to_submit of Review_id.t
  | Invalid_line_range of Line_range.t
  | Lines_out_of_range of Path.t * Line_range.t * int
  | Path_not_in_patchset of Path.t * Oid.t
  | Detached_head
  | Branch_not_found of string
  | No_merge_base of string * Oid.t
  | Git_failed of string list * string
  | Schema_mismatch of Schema_problem.t list
  | No_author  (** No name given, and no [user.name] in git config. *)
  | Agent_needs_name
      (** An agent with no name of its own: [user.name] in git config is the
          person's, not the agent's. *)
  | Author_kind_mismatch of {
      author : Author.t;
      acted_as : Author_kind.t;  (** The kind the name first acted as. *)
      claimed : Author_kind.t;  (** The kind it claims now. *)
    }  (** A name acting as a person and as an agent. *)
  | No_route of string * string  (** A method and path the web API lacks. *)
  | Host_not_allowed of string option
      (** A web request's [Host] header, if it had one, that isn't the server's
          own address: a sign of DNS rebinding. *)
  | Origin_not_allowed of string
      (** A web request from a page on another site. *)
  | Invalid_body of string
      (** A request body that isn't the JSON expected; the parser's reason. *)
  | Invalid_query of string * string  (** A query parameter and its value. *)
  | Missing_query of string  (** A query parameter the route needs. *)
  | Review_state_not_settable of Review_state_kind.t
      (** A state a review can't be patched to: only a verdict approves. *)
  | Commit_not_found of Oid.t
  | Blob_not_found of Blob_id.t
  | Unknown_key_action of string
      (** A variable in git config's [nit.keys] section that names no action. *)
  | Invalid_key of Key_action.t * key_problem
  | Key_bound_twice of Key.t * Key_action.t * Key_action.t
      (** Two actions given the same key, in the order the help lists them. *)
  | Unknown_theme_setting of string
      (** A variable in git config's [nit.theme] section other than [light] and
          [dark]. *)
  | Unknown_theme of Appearance.t * string option
      (** The value set for the appearance, if any, which names no theme. *)
  | Invalid_port of string
      (** The value of git config's [nit.port], which isn't a port. *)
  | No_index_command
      (** {!Index_command.path} sets none, or is missing and git config sets
          none. *)
  | Index_command_in_git_config of Index_command.t
      (** It runs without being allowed, so there is nothing to answer. *)
  | Index_command_file_exists
      (** {!Index_command.path} is used rather than what git config sets. *)
  | No_projects_found of string list
      (** Git tracks no file with these names, which projects have. *)
  | Invalid_index_approval of Index_command.t * string
      (** The value of the command's {!Index_command.approved_setting}, which is
          neither [y] nor [n]. *)
  | Index_command_not_allowed of Index_command.t
      (** Someone denied it, or nobody has answered. *)
  | Event_filter_failed of { filter : string; reason : string }
      (** On an event; query-json's reason. *)
  | Commit_not_indexed of Oid.t
  | No_index_log of Oid.t
      (** The index command hasn't run on it since serve started, or has since
          run on another commit, whose output replaced its own. *)
  | File_not_found of Path.t * Oid.t  (** At this commit. *)
  | Name_outside_file of { commit : Oid.t; path : Path.t; line : Line.t }
      (** The commit's index has a name on this line that the file doesn't. *)
  | Uncommitted_changes  (** In the working tree, to files git tracks. *)
  | Changed_while_indexing  (** The commit checked out, or a file git tracks. *)
  | Index_command_failed of Index_command.t * command_end
  | No_scip_files of Index_command.t  (** It succeeded but wrote none. *)
  | Invalid_scip_file of Path.t * scip_problem  (** With its name. *)
  | Port_in_use of Port.t  (** A port on 127.0.0.1 something else listens on. *)
  | Language_server_failed of string * server_problem  (** With its command. *)
  | No_files_to_index of string list
      (** Git tracks none with these extensions. *)

exception Error of t

let fail e = raise (Error e)

(* What the option holds, for [option |> Error.or_fail error]. *)
let or_fail error = function Some v -> v | None -> fail error

(* The [error] field of a failure, for callers to branch on. *)
let kind = function
  | Review_not_found _ -> "review_not_found"
  | Thread_not_found _ -> "thread_not_found"
  | Draft_entry_not_found _ -> "draft_entry_not_found"
  | Review_closed _ -> "review_closed"
  | Open_review_exists _ -> "open_review_exists"
  | Author_only _ -> "author_only"
  | Reviewer_only _ -> "reviewer_only"
  | Invalid_thread_transition _ -> "invalid_thread_transition"
  | Nothing_to_submit _ -> "nothing_to_submit"
  | Invalid_line_range _ -> "invalid_line_range"
  | Lines_out_of_range _ -> "lines_out_of_range"
  | Path_not_in_patchset _ -> "path_not_in_patchset"
  | Detached_head -> "detached_head"
  | Branch_not_found _ -> "branch_not_found"
  | No_merge_base _ -> "no_merge_base"
  | Git_failed _ -> "git_failed"
  | Schema_mismatch _ -> "schema_mismatch"
  | No_author -> "no_author"
  | Agent_needs_name -> "agent_needs_name"
  | Author_kind_mismatch _ -> "author_kind_mismatch"
  | No_route _ -> "no_route"
  | Host_not_allowed _ -> "host_not_allowed"
  | Origin_not_allowed _ -> "origin_not_allowed"
  | Invalid_body _ -> "invalid_body"
  | Invalid_query _ -> "invalid_query"
  | Missing_query _ -> "missing_query"
  | Review_state_not_settable _ -> "review_state_not_settable"
  | Commit_not_found _ -> "commit_not_found"
  | Blob_not_found _ -> "blob_not_found"
  | Unknown_key_action _ -> "unknown_key_action"
  | Invalid_key _ -> "invalid_key"
  | Key_bound_twice _ -> "key_bound_twice"
  | Unknown_theme_setting _ -> "unknown_theme_setting"
  | Unknown_theme _ -> "unknown_theme"
  | Invalid_port _ -> "invalid_port"
  | No_index_command -> "no_index_command"
  | Index_command_in_git_config _ -> "index_command_in_git_config"
  | Index_command_file_exists -> "index_command_file_exists"
  | No_projects_found _ -> "no_projects_found"
  | Index_command_not_allowed _ -> "index_command_not_allowed"
  | Event_filter_failed _ -> "event_filter_failed"
  | Commit_not_indexed _ -> "commit_not_indexed"
  | No_index_log _ -> "no_index_log"
  | File_not_found _ -> "file_not_found"
  | Name_outside_file _ -> "name_outside_file"
  | Uncommitted_changes -> "uncommitted_changes"
  | Changed_while_indexing -> "changed_while_indexing"
  | Index_command_failed _ -> "index_command_failed"
  | No_scip_files _ -> "no_scip_files"
  | Invalid_scip_file _ -> "invalid_scip_file"
  | Invalid_index_approval _ -> "invalid_index_approval"
  | Port_in_use _ -> "port_in_use"
  | Language_server_failed _ -> "language_server_failed"
  | No_files_to_index _ -> "no_files_to_index"

let action_code = function
  | Address_thread -> "address_thread"
  | Resolve_thread -> "resolve_thread"
  | Reopen_thread -> "reopen_thread"
  | Approve -> "approve"
  | Request_changes -> "request_changes"
  | Edit_description -> "edit_description"

let action_text = function
  | Address_thread -> "mark a thread addressed"
  | Resolve_thread -> "resolve a thread"
  | Reopen_thread -> "reopen a thread"
  | Approve -> "approve"
  | Request_changes -> "request changes"
  | Edit_description -> "edit the review's description"

let pp_kind ppf : Author_kind.t -> unit = function
  | `Person -> Format.pp_print_string ppf "a person"
  | `Agent -> Format.pp_print_string ppf "an agent"

let problem_code = function
  | No_key -> "no_key"
  | Unknown_modifier _ -> "unknown_modifier"
  | Unknown_key _ -> "unknown_key"
  | Shift_with_character _ -> "shift_with_character"

let server_problem_code = function
  | Not_started _ -> "not_started"
  | Exited -> "exited"
  | No_answer -> "no_answer"
  | Refused _ -> "refused"
  | Unexpected_answer _ -> "unexpected_answer"
  | No_semantic_tokens -> "no_semantic_tokens"
  | No_utf8_positions -> "no_utf8_positions"
  | No_definitions -> "no_definitions"

let server_problem_message = function
  | Not_started reason ->
      Format.asprintf "couldn't be started: %a" Eio.Exn.pp reason
  | Exited -> "exited before it answered"
  | No_answer -> "didn't answer in time"
  | Refused reason -> Format.asprintf "refused a request: %s" reason
  | Unexpected_answer reason ->
      Format.asprintf "gave an answer that wasn't expected: %s" reason
  | No_semantic_tokens -> "doesn't list the names in a file (semantic tokens)"
  | No_utf8_positions -> "doesn't give positions in UTF-8"
  | No_definitions -> "found no definitions in the project; is it built?"

let pp_command_end ppf = function
  | Exited code -> Format.fprintf ppf "exited with code %d" code
  | Signaled signal ->
      Format.fprintf ppf "was killed by %a" Code.string
        (Sys.signal_to_string signal)

let command_end_field = function
  | Exited code -> ("exit_code", `Int code)
  | Signaled signal -> ("signal", `String (Sys.signal_to_string signal))

let scip_problem_code = function
  | Not_scip _ -> "not_scip"
  | Outside_repository _ -> "outside_repository"
  | Malformed_range _ -> "malformed_range"
  | Outside_document _ -> "outside_document"

let pp_scip_problem ppf = function
  | Not_scip e ->
      Format.fprintf ppf "isn't a SCIP index: %s" (Printexc.to_string e)
  | Outside_repository root ->
      Format.fprintf ppf "indexes %a, which isn't in the repository" Code.string
        root
  | Malformed_range path ->
      Format.fprintf ppf "has a malformed range in %a" Code.path path
  | Outside_document (path, line) ->
      Format.fprintf ppf "has a position on line %a of %a that isn't there"
        Line.pp line Code.path path

let pp_list pp =
  Format.pp_print_list
    ~pp_sep:(fun ppf () -> Format.pp_print_string ppf ", ")
    pp

let pp_not_a_theme ppf = function
  | Some value ->
      Format.fprintf ppf "is %a, which isn't a theme" Code.string value
  | None -> Format.pp_print_string ppf "has no value"

let problem_message = function
  | No_key -> "no key is given"
  | Unknown_modifier m ->
      Format.asprintf
        "%a isn't a modifier; they are `ctrl`, `alt`, `shift` and `meta`"
        Code.string m
  | Unknown_key k ->
      Format.asprintf "%a is neither one character nor the name of a key (%a)"
        Code.string k
        (pp_list (Code.pp Named_key.pp))
        Named_key.all
  | Shift_with_character c ->
      Format.asprintf
        "%a: write the character shift types instead, such as `J` for \
         `shift+j` or `?` for `shift+/`"
        (Code.pp (fun ppf -> Format.fprintf ppf "shift+%s"))
        c

(* The [message] field of a failure, for people. *)
let message = function
  | Review_not_found r -> Format.asprintf "no review %a" Review_id.pp r
  | Thread_not_found (r, t) ->
      Format.asprintf "review %a has no thread %a" Review_id.pp r Thread_no.pp t
  | Draft_entry_not_found (r, e) ->
      Format.asprintf "you have no draft entry %a on review %a"
        Draft_entry_id.pp e Review_id.pp r
  | Review_closed r -> Format.asprintf "review %a is closed" Review_id.pp r
  | Open_review_exists (b, r) ->
      Format.asprintf "branch %a already has open review %a" Code.string b
        Review_id.pp r
  | Author_only a ->
      Format.asprintf "only the review's author may %s" (action_text a)
  | Reviewer_only a -> Format.asprintf "only a reviewer may %s" (action_text a)
  | Invalid_thread_transition (t, from, to_) ->
      Format.asprintf "thread %a is %a and can't become %a" Thread_no.pp t
        Thread_state.pp from Thread_state.pp to_
  | Nothing_to_submit r ->
      Format.asprintf
        "nothing to submit on review %a: no draft entries, no body and no \
         verdict"
        Review_id.pp r
  | Invalid_line_range l ->
      Format.asprintf "invalid line range %a: it is backwards" Line_range.pp l
  | Lines_out_of_range (p, l, len) ->
      Format.asprintf "lines %a are outside %a, which has %d lines"
        Line_range.pp l Code.path p len
  | Path_not_in_patchset (p, oid) | File_not_found (p, oid) ->
      Format.asprintf "%a doesn't exist in %a" Code.path p
        (Code.pp Oid.pp_short) oid
  | Name_outside_file { commit; path; line } ->
      Format.asprintf
        "the index of %a has a name on line %a of %a that isn't there"
        (Code.pp Oid.pp_short) commit Line.pp line Code.path path
  | Detached_head -> "`HEAD` is detached; check out the branch to review"
  | Branch_not_found b -> Format.asprintf "no branch %a" Code.string b
  | No_merge_base (base, head) ->
      Format.asprintf "%a and %a have no common ancestor" Code.string base
        (Code.pp Oid.pp_short) head
  | Git_failed (args, err) ->
      Format.asprintf "%a failed: %s" Code.string
        (String.concat " " ("git" :: args))
        (String.trim err)
  | Schema_mismatch problems ->
      Format.asprintf "the database doesn't match the code's migrations: %s"
        (problems |> List.map Schema_problem.message |> String.concat "; ")
  | No_author ->
      "no name to act as: pass `--as`, set `GIT_NIT_AUTHOR` or set `user.name` \
       in git config"
  | Agent_needs_name ->
      "an agent needs a name of its own: pass `--as` or set `GIT_NIT_AUTHOR`, \
       rather than acting as `user.name` from git config"
  | Author_kind_mismatch { author; acted_as; claimed } ->
      Format.asprintf
        "%a has acted as %a and can't act as %a too: act under another name"
        Author.pp author pp_kind acted_as pp_kind claimed
  | No_route (meth, path) ->
      Format.asprintf "no route for %a" Code.string
        (Format.asprintf "%s %s" meth path)
  | Host_not_allowed (Some host) ->
      Format.asprintf "requests for host %a aren't served here" Code.string host
  | Host_not_allowed None -> "a request without a `Host` header isn't served"
  | Origin_not_allowed origin ->
      Format.asprintf "requests from %a aren't allowed" Code.string origin
  | Invalid_body reason ->
      Format.asprintf "the request body isn't what was expected: %s" reason
  | Invalid_query (name, value) ->
      Format.asprintf "%a isn't a valid value for %a" Code.string value
        Code.string name
  | Missing_query name -> Format.asprintf "the query needs %a" Code.string name
  | Review_state_not_settable state ->
      Format.asprintf
        "a review can't be set to %a: only closed can be set, and a verdict \
         approves"
        Review_state_kind.pp state
  | Commit_not_found oid -> Format.asprintf "no commit %a" (Code.pp Oid.pp) oid
  | Blob_not_found blob ->
      Format.asprintf "no blob %a" (Code.pp Blob_id.pp) blob
  | Unknown_key_action name ->
      Format.asprintf
        "git config sets %a, but no action is named %a; the actions are %a"
        Code.string
        (Format.asprintf "%s.%s" Key_action.section name)
        Code.string name
        (pp_list (Code.pp Key_action.pp))
        Key_action.all
  | Invalid_key (action, problem) ->
      Format.asprintf "git config's %a doesn't name a key: %s"
        (Code.pp Key_action.pp_setting)
        action (problem_message problem)
  | Key_bound_twice (key, first, second) ->
      Format.asprintf
        "%a and %a both have the key %a; give one of them another as %a or %a \
         in git config"
        (Code.pp Key_action.pp) first (Code.pp Key_action.pp) second
        (Code.pp Key.pp) key
        (Code.pp Key_action.pp_setting)
        first
        (Code.pp Key_action.pp_setting)
        second
  | Unknown_theme_setting name ->
      Format.asprintf "git config sets %a, but the settings are %a" Code.string
        (Format.asprintf "%s.%s" Appearance.section name)
        (pp_list (Code.pp Appearance.pp_setting))
        Appearance.all
  | Unknown_theme (appearance, value) ->
      Format.asprintf "git config's %a %a; the themes are %a"
        (Code.pp Appearance.pp_setting)
        appearance pp_not_a_theme value
        (pp_list (Code.pp Theme.pp))
        Theme.all
  | Invalid_port value ->
      Format.asprintf
        "git config's %a is %a, which isn't a port from 1 to 65535" Code.string
        Port.setting Code.string value
  | No_index_command ->
      Format.asprintf
        "no index command: set %a in %a or, without that file, %a in git \
         config, as `eval \"$(git nit index setup)\"` does"
        Code.string Index_command.setting Code.path Index_command.path
        Code.string Index_command.config_setting
  | Index_command_file_exists ->
      Format.asprintf
        "%a is used rather than git config, so set %a there instead" Code.path
        Index_command.path Code.string Index_command.setting
  | No_projects_found markers ->
      Format.asprintf
        "found no project to suggest an index command for: git tracks none of \
         %a"
        (pp_list Code.string) markers
  | Index_command_in_git_config command ->
      Format.asprintf
        "%a is set as %a in git config, so it runs without being allowed; \
         unset that to stop it"
        (Code.pp Index_command.pp) command Code.string
        Index_command.config_setting
  | Index_command_not_allowed command ->
      Format.asprintf "%a wants to run %a; run `git nit index allow` to let it"
        Code.path Index_command.path (Code.pp Index_command.pp) command
  | Event_filter_failed { filter; reason } ->
      Format.asprintf "the filter %a: %s" Code.string filter reason
  | Commit_not_indexed oid ->
      Format.asprintf "%a has no code index" (Code.pp Oid.pp_short) oid
  | No_index_log oid ->
      Format.asprintf
        "no output from indexing %a: the command hasn't run on it since `git \
         nit serve` started, or has run on another commit since"
        (Code.pp Oid.pp_short) oid
  | Uncommitted_changes ->
      "the working tree has uncommitted changes, so its index wouldn't be the \
       commit's"
  | Changed_while_indexing ->
      "the commit checked out or its files changed while indexing"
  | Index_command_failed (command, ended) ->
      Format.asprintf "%a %a" (Code.pp Index_command.pp) command pp_command_end
        ended
  | No_scip_files command ->
      Format.asprintf "%a wrote no `.scip` files to %a"
        (Code.pp Index_command.pp) command
        (Code.pp (fun ppf -> Format.fprintf ppf "$%s"))
        Index_command.out_dir_variable
  | Invalid_scip_file (name, problem) ->
      Format.asprintf "%a %a" Code.path name pp_scip_problem problem
  | Invalid_index_approval (command, value) ->
      Format.asprintf "git config's %a is %a, which is neither `y` nor `n`"
        Code.string
        (Index_command.approved_setting command)
        Code.string value
  | Port_in_use port ->
      Format.asprintf
        "port %a on `127.0.0.1` is in use, but not by `git nit serve` of this \
         repository; pass `--port`, or set another as %a in git config"
        Port.pp port Code.string Port.setting
  | Language_server_failed (program, problem) ->
      Format.asprintf "the language server %a %s" Code.string program
        (server_problem_message problem)
  | No_files_to_index extensions ->
      Format.asprintf "git tracks no files ending in %a" (pp_list Code.string)
        extensions

let review r = ("review", `Int (Review_id.to_int r))
let thread t = ("thread", `Int (Thread_no.to_int t))
let text name s = (name, `String s)
let path name p = text name (Path.to_string p)
let line name l = (name, `Int (Line.to_one_based l))
let range (l : Line_range.t) = [ line "start" l.first; line "end" l.last ]

(* The facts of a failure, as the fields of its JSON object. *)
let fields = function
  | Review_not_found r | Review_closed r | Nothing_to_submit r -> [ review r ]
  | Thread_not_found (r, t) -> [ review r; thread t ]
  | Draft_entry_not_found (r, e) ->
      [ review r; ("entry", `Int (Draft_entry_id.to_int e)) ]
  | Open_review_exists (b, r) -> [ text "branch" b; review r ]
  | Author_only a | Reviewer_only a -> [ text "action" (action_code a) ]
  | Invalid_thread_transition (t, from, to_) ->
      [
        thread t;
        text "from" (Thread_state.to_string from);
        text "to" (Thread_state.to_string to_);
      ]
  | Invalid_line_range l -> range l
  | Lines_out_of_range (p, l, len) ->
      (path "path" p :: range l) @ [ ("file_lines", `Int len) ]
  | Path_not_in_patchset (p, oid) | File_not_found (p, oid) ->
      [ path "path" p; text "commit" (Oid.to_string oid) ]
  | Name_outside_file { commit; path = p; line = l } ->
      [ text "commit" (Oid.to_string commit); path "path" p; line "line" l ]
  | Detached_head | No_author | Agent_needs_name | No_index_command
  | Index_command_file_exists | Uncommitted_changes | Changed_while_indexing ->
      []
  | Author_kind_mismatch { author; acted_as; claimed } ->
      [
        text "author" (Author.to_string author);
        text "acted_as" (Author_kind.to_string acted_as);
        text "claimed" (Author_kind.to_string claimed);
      ]
  | No_route (meth, path) -> [ text "method" meth; text "path" path ]
  | Host_not_allowed host ->
      [ ("host", match host with Some h -> `String h | None -> `Null) ]
  | Origin_not_allowed origin -> [ text "origin" origin ]
  | Invalid_body reason -> [ text "reason" reason ]
  | Invalid_query (name, value) -> [ text "parameter" name; text "value" value ]
  | Missing_query name -> [ text "parameter" name ]
  | Review_state_not_settable state ->
      [ text "state" (Review_state_kind.to_string state) ]
  | Branch_not_found b -> [ text "branch" b ]
  | No_merge_base (base, head) ->
      [ text "base" base; text "head" (Oid.to_string head) ]
  | Git_failed (args, err) ->
      [
        ("args", `List (List.map (fun a -> `String a) args)); text "stderr" err;
      ]
  | Schema_mismatch problems ->
      [ ("problems", `List (List.map Schema_problem.json problems)) ]
  | Event_filter_failed { filter; reason } ->
      [ text "filter" filter; text "reason" reason ]
  | Commit_not_found oid | Commit_not_indexed oid | No_index_log oid ->
      [ text "commit" (Oid.to_string oid) ]
  | Blob_not_found blob -> [ text "blob" (Blob_id.to_string blob) ]
  | Unknown_key_action name ->
      [ text "setting" (Format.asprintf "%s.%s" Key_action.section name) ]
  | Invalid_key (action, problem) ->
      [
        text "action" (Key_action.to_string action);
        text "problem" (problem_code problem);
      ]
  | Key_bound_twice (key, first, second) ->
      [
        text "key" (Format.asprintf "%a" Key.pp key);
        ( "actions",
          `List
            [
              `String (Key_action.to_string first);
              `String (Key_action.to_string second);
            ] );
      ]
  | Unknown_theme_setting name ->
      [ text "setting" (Format.asprintf "%s.%s" Appearance.section name) ]
  | Unknown_theme (appearance, value) ->
      [
        text "setting" (Format.asprintf "%a" Appearance.pp_setting appearance);
        ("value", match value with Some value -> `String value | None -> `Null);
      ]
  | Invalid_port value -> [ text "setting" Port.setting; text "value" value ]
  | Index_command_in_git_config command
  | Index_command_not_allowed command
  | No_scip_files command ->
      [ text "command" command ]
  | Index_command_failed (command, ended) ->
      [ text "command" command; command_end_field ended ]
  | Invalid_scip_file (name, problem) ->
      [ path "file" name; text "problem" (scip_problem_code problem) ]
  | Invalid_index_approval (command, value) ->
      [
        text "setting" (Index_command.approved_setting command);
        text "value" value;
      ]
  | Port_in_use port -> [ ("port", `Int port) ]
  | Language_server_failed (program, problem) ->
      [ text "server" program; text "problem" (server_problem_code problem) ]
  | No_projects_found markers ->
      [ ("files", `List (List.map (fun m -> `String m) markers)) ]
  | No_files_to_index extensions ->
      [ ("extensions", `List (List.map (fun e -> `String e) extensions)) ]

(* A failure as JSON: its code, its facts and its message. *)
let json e : Yojson.Safe.t =
  `Assoc
    ((("error", `String (kind e)) :: fields e)
    @ [ ("message", `String (message e)) ])
