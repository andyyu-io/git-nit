(* Every way a request can break a rule. Operations raise [Error]. *)

open Types

(* Actions limited to one role. *)
type action =
  | Address_thread
  | Resolve_thread
  | Reopen_thread
  | Approve
  | Request_changes
  | Edit_review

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
  | Forge_command_failed of string list * string
      (** The command of a forge, such as [gh], and what it printed to stderr.
      *)
  | Forge_command_missing of string
  | Forge_timed_out of int  (** After how many seconds. *)
  | No_remote_for_pull_request of string  (** The pull request's URL. *)
  | Pull_request_branch_has_commits of string
      (** The local branch for a pull request, with commits of someone's own
          that updating it would lose. *)
  | Pull_request_worktree_has_changes of Path.t
      (** The worktree for a pull request, with uncommitted changes that
          updating it would lose. *)
  | Pull_request_person_only of Review_id.t
      (** An agent writing on a pull request, which would appear as written by
          the person logged in to the forge. *)
  | Pull_request_comment_needs_review of Review_id.t
      (** A comment by itself on a pull request, which git-nit can't publish on
          its forge. *)
  | Lines_not_in_diff of Path.t * Line_range.t
      (** Lines a forge takes no comment on, as its diff doesn't show them. *)
  | Drafted_lines_gone of Draft_entry_id.t * Path.t
      (** A drafted thread on lines the latest patchset doesn't have. *)
  | Forge_draft_exists of string
      (** The URL of a draft the person started on the forge themselves. *)
  | Submit_under_way
  | Published_already of Review_id.t
      (** A submit whose outcome wasn't known turns out to have worked. *)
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
  | Unknown_theme of {
      appearance : Appearance.t;
      value : string option;  (** The value set, if any. *)
      themes : Theme_name.t list;  (** Those there are. *)
    }  (** An appearance set to what names no theme. *)
  | Unknown_theme_variable of Theme_name.t * string
      (** A variable of a theme of the user's own that is neither [base] nor a
          colour. *)
  | Unknown_theme_base of {
      theme : Theme_name.t;
      value : string option;  (** The value set, if any. *)
      bases : Theme_name.t list;  (** What it could be. *)
    }  (** A theme's [base] set to what names no theme git-nit comes with. *)
  | Invalid_colour of {
      theme : Theme_name.t;
      colour : Theme_colour.t;
      value : string option;  (** The value set, if any. *)
    }  (** A theme's colour set to what isn't one in hex. *)
  | Builtin_theme_redefined of Theme_name.t
      (** A theme of the user's own with the name of one git-nit comes with. *)
  | Invalid_port of string
      (** The value of git config's [nit.port], which isn't a port. *)
  | No_index_command
      (** {!Index_command.path} sets none, or is missing and git config sets
          none. *)
  | Index_command_in_git_config of Index_command.t
      (** It runs without being allowed, so there is nothing to answer. *)
  | Index_command_file_exists of Index_command.t option
      (** {!Index_command.path} is used rather than what git config sets; the
          command it sets, if any. *)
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

(* What we say of a failure: its code, for callers to branch on, its facts, as
   the fields of its JSON object, and its message, for people. *)
type description = {
  code : string;
  facts : (string * Yojson.Safe.t) list;
  message : string;
}

let describe_as code facts =
  Format.kasprintf (fun message -> { code; facts; message })

let action_code = function
  | Address_thread -> "address_thread"
  | Resolve_thread -> "resolve_thread"
  | Reopen_thread -> "reopen_thread"
  | Approve -> "approve"
  | Request_changes -> "request_changes"
  | Edit_review -> "edit_review"

let action_text = function
  | Address_thread -> "mark a thread addressed"
  | Resolve_thread -> "resolve a thread"
  | Reopen_thread -> "reopen a thread"
  | Approve -> "approve"
  | Request_changes -> "request changes"
  | Edit_review -> "edit the review's title or description"

let pp_kind ppf : Author_kind.t -> unit = function
  | `Person -> Format.pp_print_string ppf "a person"
  | `Agent -> Format.pp_print_string ppf "an agent"

let pp_list pp =
  Format.pp_print_list
    ~pp_sep:(fun ppf () -> Format.pp_print_string ppf ", ")
    pp

let describe_key_problem = function
  | No_key -> describe_as "no_key" [] "no key is given"
  | Unknown_modifier m ->
      describe_as "unknown_modifier" []
        "%a isn't a modifier; they are `ctrl`, `alt`, `shift` and `meta`"
        Code.string m
  | Unknown_key k ->
      describe_as "unknown_key" []
        "%a is neither one character nor the name of a key (%a)" Code.string k
        (pp_list (Code.pp Named_key.pp))
        Named_key.all
  | Shift_with_character c ->
      describe_as "shift_with_character" []
        "%a: write the character shift types instead, such as `J` for \
         `shift+j` or `?` for `shift+/`"
        (Code.pp (fun ppf -> Format.fprintf ppf "shift+%s"))
        c

let describe_server_problem = function
  | Not_started reason ->
      describe_as "not_started" [] "couldn't be started: %a" Eio.Exn.pp reason
  | Exited -> describe_as "exited" [] "exited before it answered"
  | No_answer -> describe_as "no_answer" [] "didn't answer in time"
  | Refused reason -> describe_as "refused" [] "refused a request: %s" reason
  | Unexpected_answer reason ->
      describe_as "unexpected_answer" []
        "gave an answer that wasn't expected: %s" reason
  | No_semantic_tokens ->
      describe_as "no_semantic_tokens" []
        "doesn't list the names in a file (semantic tokens)"
  | No_utf8_positions ->
      describe_as "no_utf8_positions" [] "doesn't give positions in UTF-8"
  | No_definitions ->
      describe_as "no_definitions" []
        "found no definitions in the project; is it built?"

let describe_scip_problem = function
  | Not_scip e ->
      describe_as "not_scip" [] "isn't a SCIP index: %s" (Printexc.to_string e)
  | Outside_repository root ->
      describe_as "outside_repository" []
        "indexes %a, which isn't in the repository" Code.string root
  | Malformed_range path ->
      describe_as "malformed_range" [] "has a malformed range in %a" Code.path
        path
  | Outside_document (path, line) ->
      describe_as "outside_document" []
        "has a position on line %a of %a that isn't there" Line.pp line
        Code.path path

let pp_command_end ppf = function
  | Exited code -> Format.fprintf ppf "exited with code %d" code
  | Signaled signal ->
      Format.fprintf ppf "was killed by %a" Code.string
        (Sys.signal_to_string signal)

(* What is wrong with a setting's value, which should have been [expected]. *)
let pp_not expected ppf = function
  | Some "" | None -> Format.pp_print_string ppf "has no value"
  | Some value ->
      Format.fprintf ppf "is %a, which isn't %s" Code.string value expected

(* Facts, each a name and its value. *)

let text name s = (name, `String s)
let optional_text name = function Some s -> text name s | None -> (name, `Null)
let texts name all = (name, `List (List.map (fun s -> `String s) all))
let review r = ("review", `Int (Review_id.to_int r))
let thread t = ("thread", `Int (Thread_no.to_int t))
let commit oid = text "commit" (Oid.to_string oid)
let path name p = text name (Path.to_string p)
let line name l = (name, `Int (Line.to_one_based l))
let range (l : Line_range.t) = [ line "start" l.first; line "end" l.last ]

let command_end = function
  | Exited code -> ("exit_code", `Int code)
  | Signaled signal -> text "signal" (Sys.signal_to_string signal)

let not_in_commit code p oid =
  describe_as code
    [ path "path" p; commit oid ]
    "%a doesn't exist in %a" Code.path p (Code.pp Oid.pp_short) oid

let describe = function
  | Review_not_found r ->
      describe_as "review_not_found" [ review r ] "no review %a" Review_id.pp r
  | Thread_not_found (r, t) ->
      describe_as "thread_not_found"
        [ review r; thread t ]
        "review %a has no thread %a" Review_id.pp r Thread_no.pp t
  | Draft_entry_not_found (r, e) ->
      describe_as "draft_entry_not_found"
        [ review r; ("entry", `Int (Draft_entry_id.to_int e)) ]
        "you have no draft entry %a on review %a" Draft_entry_id.pp e
        Review_id.pp r
  | Review_closed r ->
      describe_as "review_closed"
        [ review r ]
        "review %a is closed" Review_id.pp r
  | Open_review_exists (b, r) ->
      describe_as "open_review_exists"
        [ text "branch" b; review r ]
        "branch %a already has open review %a" Code.string b Review_id.pp r
  | Author_only a ->
      describe_as "author_only"
        [ text "action" (action_code a) ]
        "only the review's author may %s" (action_text a)
  | Reviewer_only a ->
      describe_as "reviewer_only"
        [ text "action" (action_code a) ]
        "only a reviewer may %s" (action_text a)
  | Invalid_thread_transition (t, from, to_) ->
      describe_as "invalid_thread_transition"
        [
          thread t;
          text "from" (Thread_state.to_string from);
          text "to" (Thread_state.to_string to_);
        ]
        "thread %a is %a and can't become %a" Thread_no.pp t Thread_state.pp
        from Thread_state.pp to_
  | Nothing_to_submit r ->
      describe_as "nothing_to_submit"
        [ review r ]
        "nothing to submit on review %a: no draft entries, no body and no \
         verdict"
        Review_id.pp r
  | Invalid_line_range l ->
      describe_as "invalid_line_range" (range l)
        "invalid line range %a: it is backwards" Line_range.pp l
  | Lines_out_of_range (p, l, len) ->
      describe_as "lines_out_of_range"
        ((path "path" p :: range l) @ [ ("file_lines", `Int len) ])
        "lines %a are outside %a, which has %d lines" Line_range.pp l Code.path
        p len
  | Path_not_in_patchset (p, oid) -> not_in_commit "path_not_in_patchset" p oid
  | File_not_found (p, oid) -> not_in_commit "file_not_found" p oid
  | Name_outside_file { commit = oid; path = p; line = l } ->
      describe_as "name_outside_file"
        [ commit oid; path "path" p; line "line" l ]
        "the index of %a has a name on line %a of %a that isn't there"
        (Code.pp Oid.pp_short) oid Line.pp l Code.path p
  | Detached_head ->
      describe_as "detached_head" []
        "`HEAD` is detached; check out the branch to review"
  | Branch_not_found b ->
      describe_as "branch_not_found"
        [ text "branch" b ]
        "no branch %a" Code.string b
  | No_merge_base (base, head) ->
      describe_as "no_merge_base"
        [ text "base" base; text "head" (Oid.to_string head) ]
        "%a and %a have no common ancestor" Code.string base
        (Code.pp Oid.pp_short) head
  | Git_failed (args, err) ->
      describe_as "git_failed"
        [ texts "args" args; text "stderr" err ]
        "%a failed: %s" Code.string
        (String.concat " " ("git" :: args))
        (String.trim err)
  | Forge_command_failed (command, err) ->
      describe_as "forge_command_failed"
        [ texts "command" command; text "stderr" err ]
        "%a failed: %s" Code.string
        (String.concat " " command)
        (String.trim err)
  | Forge_command_missing command ->
      describe_as "forge_command_missing"
        [ text "command" command ]
        "%a isn't installed; git-nit reads pull requests and publishes on them \
         with it"
        Code.string command
  | Forge_timed_out seconds ->
      describe_as "forge_timed_out"
        [ ("seconds", `Int seconds) ]
        "the forge gave no answer in %d s" seconds
  | No_remote_for_pull_request url ->
      describe_as "no_remote_for_pull_request"
        [ text "url" url ]
        "no git remote is the repository of %s; if it was renamed, give the \
         remote its new name with `git remote set-url`"
        url
  | Pull_request_branch_has_commits b ->
      describe_as "pull_request_branch_has_commits"
        [ text "branch" b ]
        "branch %a has commits the pull request doesn't, which updating it \
         would lose; move them to another branch"
        Code.string b
  | Pull_request_worktree_has_changes p ->
      describe_as "pull_request_worktree_has_changes"
        [ path "worktree" p ]
        "%a has uncommitted changes, which updating it would lose" Code.path p
  | Pull_request_person_only r ->
      describe_as "pull_request_person_only"
        [ review r ]
        "review %a is of a pull request, where only a person can comment"
        Review_id.pp r
  | Pull_request_comment_needs_review r ->
      describe_as "pull_request_comment_needs_review"
        [ review r ]
        "review %a is of a pull request, where a comment is published by \
         submitting a review"
        Review_id.pp r
  | Lines_not_in_diff (p, range) ->
      describe_as "lines_not_in_diff"
        [
          path "path" p;
          line "line_start" range.first;
          line "line_end" range.last;
        ]
        "the pull request's diff doesn't show lines %a-%a of %a together, so \
         they can't be commented on there"
        Line.pp range.first Line.pp range.last Code.path p
  | Drafted_lines_gone (entry, p) ->
      describe_as "drafted_lines_gone"
        [ ("entry", `Int (Draft_entry_id.to_int entry)); path "path" p ]
        "draft entry %a is on lines of %a that the pull request's diff no \
         longer shows; discard it to submit the rest"
        Draft_entry_id.pp entry Code.path p
  | Forge_draft_exists url ->
      describe_as "forge_draft_exists"
        [ text "url" url ]
        "you have a pending review on the pull request; submit or discard it \
         first: %s"
        url
  | Submit_under_way ->
      describe_as "submit_under_way" []
        "another submit to a pull request of this repository is still under way"
  | Published_already r ->
      describe_as "published_already"
        [ review r ]
        "your last submit on review %a did reach the pull request; submit \
         again if there is more to publish"
        Review_id.pp r
  | Schema_mismatch problems ->
      describe_as "schema_mismatch"
        [ ("problems", `List (List.map Schema_problem.json problems)) ]
        "the database doesn't match the code's migrations: %s"
        (problems |> List.map Schema_problem.message |> String.concat "; ")
  | No_author ->
      describe_as "no_author" []
        "no name to act as: pass `--as`, set `GIT_NIT_AUTHOR` or set \
         `user.name` in git config"
  | Agent_needs_name ->
      describe_as "agent_needs_name" []
        "an agent needs a name of its own: pass `--as` or set \
         `GIT_NIT_AUTHOR`, rather than acting as `user.name` from git config"
  | Author_kind_mismatch { author; acted_as; claimed } ->
      describe_as "author_kind_mismatch"
        [
          text "author" (Author.to_string author);
          text "acted_as" (Author_kind.to_string acted_as);
          text "claimed" (Author_kind.to_string claimed);
        ]
        "%a has acted as %a and can't act as %a too: act under another name"
        Author.pp author pp_kind acted_as pp_kind claimed
  | No_route (meth, path) ->
      describe_as "no_route"
        [ text "method" meth; text "path" path ]
        "no route for %a" Code.string
        (Format.asprintf "%s %s" meth path)
  | Host_not_allowed (Some host) ->
      describe_as "host_not_allowed"
        [ text "host" host ]
        "requests for host %a aren't served here" Code.string host
  | Host_not_allowed None ->
      describe_as "host_not_allowed"
        [ ("host", `Null) ]
        "a request without a `Host` header isn't served"
  | Origin_not_allowed origin ->
      describe_as "origin_not_allowed"
        [ text "origin" origin ]
        "requests from %a aren't allowed" Code.string origin
  | Invalid_body reason ->
      describe_as "invalid_body"
        [ text "reason" reason ]
        "the request body isn't what was expected: %s" reason
  | Invalid_query (name, value) ->
      describe_as "invalid_query"
        [ text "parameter" name; text "value" value ]
        "%a isn't a valid value for %a" Code.string value Code.string name
  | Missing_query name ->
      describe_as "missing_query"
        [ text "parameter" name ]
        "the query needs %a" Code.string name
  | Review_state_not_settable state ->
      describe_as "review_state_not_settable"
        [ text "state" (Review_state_kind.to_string state) ]
        "a review can't be set to %a: only closed can be set, and a verdict \
         approves"
        Review_state_kind.pp state
  | Commit_not_found oid ->
      describe_as "commit_not_found"
        [ commit oid ]
        "no commit %a" (Code.pp Oid.pp) oid
  | Blob_not_found blob ->
      describe_as "blob_not_found"
        [ text "blob" (Blob_id.to_string blob) ]
        "no blob %a" (Code.pp Blob_id.pp) blob
  | Unknown_key_action name ->
      let setting = Format.asprintf "%s.%s" Key_action.section name in
      describe_as "unknown_key_action"
        [ text "setting" setting ]
        "git config sets %a, but no action is named %a; the actions are %a"
        Code.string setting Code.string name
        (pp_list (Code.pp Key_action.pp))
        Key_action.all
  | Invalid_key (action, problem) ->
      let problem = describe_key_problem problem in
      describe_as "invalid_key"
        [
          text "action" (Key_action.to_string action);
          text "problem" problem.code;
        ]
        "git config's %a doesn't name a key: %s"
        (Code.pp Key_action.pp_setting)
        action problem.message
  | Key_bound_twice (key, first, second) ->
      describe_as "key_bound_twice"
        [
          text "key" (Format.asprintf "%a" Key.pp key);
          texts "actions"
            [ Key_action.to_string first; Key_action.to_string second ];
        ]
        "%a and %a both have the key %a; give one of them another as %a or %a \
         in git config"
        (Code.pp Key_action.pp) first (Code.pp Key_action.pp) second
        (Code.pp Key.pp) key
        (Code.pp Key_action.pp_setting)
        first
        (Code.pp Key_action.pp_setting)
        second
  | Unknown_theme_setting name ->
      let setting = Format.asprintf "%s.%s" Appearance.section name in
      describe_as "unknown_theme_setting"
        [ text "setting" setting ]
        "git config sets %a, but the settings are %a, and those of a theme of \
         your own, `%s.<name>.<setting>`"
        Code.string setting
        (pp_list (Code.pp Appearance.pp_setting))
        Appearance.all Appearance.section
  | Unknown_theme { appearance; value; themes } ->
      describe_as "unknown_theme"
        [
          text "setting" (Format.asprintf "%a" Appearance.pp_setting appearance);
          optional_text "value" value;
        ]
        "git config's %a %a; the themes are %a"
        (Code.pp Appearance.pp_setting)
        appearance (pp_not "a theme") value
        (pp_list (Code.pp Theme_name.pp))
        themes
  | Unknown_theme_variable (theme, name) ->
      let setting =
        Format.asprintf "%a.%s" Custom_theme.pp_section theme name
      in
      describe_as "unknown_theme_variable"
        [ text "setting" setting ]
        "git config sets %a, but a theme has no %a; it has %a" Code.string
        setting Code.string name
        (pp_list (Code.pp Custom_theme.pp_variable))
        Custom_theme.variables
  | Unknown_theme_base { theme; value; bases } ->
      let pp_setting = Custom_theme.pp_setting theme in
      describe_as "unknown_theme_base"
        [
          text "setting" (Format.asprintf "%a" pp_setting Base);
          optional_text "value" value;
        ]
        "git config's %a %a; a base is one of %a" (Code.pp pp_setting) Base
        (pp_not "a theme git-nit comes with")
        value
        (pp_list (Code.pp Theme_name.pp))
        bases
  | Invalid_colour { theme; colour; value } ->
      let pp_setting = Custom_theme.pp_setting theme in
      describe_as "invalid_colour"
        [
          text "setting" (Format.asprintf "%a" pp_setting (Colour colour));
          optional_text "value" value;
        ]
        "git config's %a %a; write one as `#rgb`, `#rrggbb` or `#rrggbbaa`, in \
         double quotes in the file, where `#` otherwise starts a comment"
        (Code.pp pp_setting) (Colour colour) (pp_not "a colour") value
  | Builtin_theme_redefined theme ->
      describe_as "builtin_theme_redefined"
        [ text "theme" (Theme_name.to_string theme) ]
        "git config changes the theme %a, which git-nit comes with; give yours \
         another name, with %a as its `base`"
        (Code.pp Theme_name.pp) theme (Code.pp Theme_name.pp) theme
  | Invalid_port value ->
      describe_as "invalid_port"
        [ text "setting" Port.setting; text "value" value ]
        "git config's %a is %a, which isn't a port from 1 to 65535" Code.string
        Port.setting Code.string value
  | No_index_command ->
      describe_as "no_index_command" []
        "no index command: set %a in %a or, without that file, %a in git \
         config, as `git nit index setup --apply` does"
        Code.string Index_command.setting Code.path Index_command.path
        Code.string Index_command.config_setting
  | Index_command_in_git_config command ->
      describe_as "index_command_in_git_config"
        [ text "command" command ]
        "%a is set as %a in git config, so it runs without being allowed; \
         unset that to stop it"
        (Code.pp Index_command.pp) command Code.string
        Index_command.config_setting
  | Index_command_file_exists (Some command) ->
      describe_as "index_command_file_exists"
        [ text "command" command ]
        "already set up: %a runs %a; to change that, edit %a there" Code.path
        Index_command.path (Code.pp Index_command.pp) command Code.string
        Index_command.setting
  | Index_command_file_exists None ->
      describe_as "index_command_file_exists" []
        "%a is used rather than git config, but sets no command; set %a there"
        Code.path Index_command.path Code.string Index_command.setting
  | No_projects_found markers ->
      describe_as "no_projects_found"
        [ texts "files" markers ]
        "found no project to suggest an index command for: git tracks none of \
         %a"
        (pp_list Code.string) markers
  | Invalid_index_approval (command, value) ->
      let setting = Index_command.approved_setting command in
      describe_as "invalid_index_approval"
        [ text "setting" setting; text "value" value ]
        "git config's %a is %a, which is neither `y` nor `n`" Code.string
        setting Code.string value
  | Index_command_not_allowed command ->
      describe_as "index_command_not_allowed"
        [ text "command" command ]
        "%a wants to run %a; run `git nit index allow` to let it" Code.path
        Index_command.path (Code.pp Index_command.pp) command
  | Event_filter_failed { filter; reason } ->
      describe_as "event_filter_failed"
        [ text "filter" filter; text "reason" reason ]
        "the filter %a: %s" Code.string filter reason
  | Commit_not_indexed oid ->
      describe_as "commit_not_indexed"
        [ commit oid ]
        "%a has no code index" (Code.pp Oid.pp_short) oid
  | No_index_log oid ->
      describe_as "no_index_log"
        [ commit oid ]
        "no output from indexing %a: the command hasn't run on it since `git \
         nit serve` started, or has run on another commit since"
        (Code.pp Oid.pp_short) oid
  | Uncommitted_changes ->
      describe_as "uncommitted_changes" []
        "the working tree has uncommitted changes, so its index wouldn't be \
         the commit's"
  | Changed_while_indexing ->
      describe_as "changed_while_indexing" []
        "the commit checked out or its files changed while indexing"
  | Index_command_failed (command, ended) ->
      describe_as "index_command_failed"
        [ text "command" command; command_end ended ]
        "%a %a" (Code.pp Index_command.pp) command pp_command_end ended
  | No_scip_files command ->
      describe_as "no_scip_files"
        [ text "command" command ]
        "%a wrote no `.scip` files to %a" (Code.pp Index_command.pp) command
        (Code.pp (fun ppf -> Format.fprintf ppf "$%s"))
        Index_command.out_dir_variable
  | Invalid_scip_file (name, problem) ->
      let problem = describe_scip_problem problem in
      describe_as "invalid_scip_file"
        [ path "file" name; text "problem" problem.code ]
        "%a %s" Code.path name problem.message
  | Port_in_use port ->
      describe_as "port_in_use"
        [ ("port", `Int port) ]
        "port %a on `127.0.0.1` is in use, but not by `git nit serve` of this \
         repository; pass `--port`, or set another as %a in git config"
        Port.pp port Code.string Port.setting
  | Language_server_failed (program, problem) ->
      let problem = describe_server_problem problem in
      describe_as "language_server_failed"
        [ text "server" program; text "problem" problem.code ]
        "the language server %a %s" Code.string program problem.message
  | No_files_to_index extensions ->
      describe_as "no_files_to_index"
        [ texts "extensions" extensions ]
        "git tracks no files ending in %a" (pp_list Code.string) extensions

let kind e = (describe e).code
let message e = (describe e).message

(* A failure as JSON: its code, its facts and its message. *)
let json e : Yojson.Safe.t =
  let { code; facts; message } = describe e in
  `Assoc ((text "error" code :: facts) @ [ text "message" message ])
