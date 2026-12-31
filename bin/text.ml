open Model
open Review
open Types

type 'a printer = Format.formatter -> 'a -> unit
type index_approval = { command : Index_command.t; approved : bool }

type index_command = {
  command : Indexes.command;
  permission : Indexes.permission;
}

let blank_line ppf () = Format.fprintf ppf "@,@,"
let comma ppf () = Format.pp_print_string ppf ", "
let list = Format.pp_print_list

(* Text people wrote, keeping its lines. *)
let lines ppf text =
  String.trim text |> String.split_on_char '\n'
  |> list Format.pp_print_string ppf

(* A block on lines of its own, indented below what it belongs to. *)
let below pp ppf x = Format.fprintf ppf "@,  @[<v>%a@]" pp x
let below_if_any pp ppf x = Option.iter (below pp ppf) x

let written text =
  match String.trim text with "" -> None | written -> Some written

let count one ppf n =
  Format.fprintf ppf "%d %s%s" n one (if n = 1 then "" else "s")

let author ppf ({ name; kind } : author) =
  match kind with
  | `Person -> Author.pp ppf name
  | `Agent -> Format.fprintf ppf "%a (agent)" Author.pp name

let closure ppf ({ by; at } : closure) =
  Format.fprintf ppf "closed by %a, %a" author by Time.pp_minute at

let review_state ppf : review_state -> unit = function
  | `Open -> Format.pp_print_string ppf "open"
  | `Approved -> Format.pp_print_string ppf "approved"
  | `Closed c -> closure ppf c

let summary ppf (r : review_summary) =
  Format.fprintf ppf "#%a %s" Review_id.pp r.id r.title;
  below
    (fun ppf () ->
      Format.fprintf ppf "%a@,%s into %s, by %a, patchset %a@,%a, %d addressed"
        review_state r.state r.branch r.base author r.author Patchset_no.pp
        r.latest_patchset (count "open thread") r.open_threads
        r.addressed_threads;
      Option.iter
        (fun (p : pull_request) -> Format.fprintf ppf "@,%s" p.url)
        r.pull_request)
    ppf ()

let reviews ppf = function
  | [] -> Format.pp_print_string ppf "No reviews."
  | reviews -> list ~pp_sep:blank_line summary ppf reviews

let summary_of_review
    ({
       id;
       title;
       author;
       branch;
       base;
       state;
       latest_patchset;
       open_threads;
       addressed_threads;
       created_at;
       updated_at;
       pull_request;
       body = _;
       patchsets = _;
     } :
      review) : review_summary =
  {
    id;
    title;
    author;
    branch;
    base;
    state;
    latest_patchset;
    open_threads;
    addressed_threads;
    created_at;
    updated_at;
    pull_request;
  }

let patchset ppf ({ n; base; head; seen_at } : patchset) =
  Format.fprintf ppf "Patchset %a, %a: %a..%a" Patchset_no.pp n Time.pp_minute
    seen_at Oid.pp_short base Oid.pp_short head

(* Each item after a blank line; nothing for none. *)
let sections pp ppf = List.iter (Format.fprintf ppf "@,@,%a" pp)

let review ppf (r : review) =
  summary ppf (summary_of_review r);
  sections lines ppf (Option.to_list (written r.body));
  sections (list patchset) ppf [ r.patchsets ]

let verdict ppf : verdict -> unit = function
  | `Comment -> Format.pp_print_string ppf "commented"
  | `Approve -> Format.pp_print_string ppf "approved"
  | `Request_changes -> Format.pp_print_string ppf "requested changes"

let batch_threads ppf (changes : thread_change list) =
  match List.map (fun (c : thread_change) -> c.thread) changes with
  | [] -> ()
  | [ thread ] -> Format.fprintf ppf ", on thread %a" Thread_no.pp thread
  | threads ->
      Format.fprintf ppf ", on threads %a"
        (list ~pp_sep:comma Thread_no.pp)
        threads

let on_patchset ppf =
  Option.iter (Format.fprintf ppf " on patchset %a" Patchset_no.pp)

let batch ppf (b : batch) =
  Format.fprintf ppf "Batch %a, %a: %a %a%s%a%a" Batch_no.pp b.n Time.pp_minute
    b.submitted_at author b.author verdict b.verdict
    (if b.dismissed then " (dismissed)" else "")
    on_patchset b.patchset batch_threads b.threads;
  below_if_any lines ppf
    (Option.bind b.comment (fun (c : review_comment) -> written c.body))

let review_comment ppf (c : review_comment) =
  Format.fprintf ppf "Comment %a, %a: %a" Review_comment_no.pp c.n
    Time.pp_minute c.created_at author c.author;
  below lines ppf c.body

let line_range ppf ({ first; last } : Line_range.t) =
  if Line.equal first last then Line.pp ppf first
  else Line_range.pp ppf { first; last }

let place ~path ~(side : side) ppf range =
  Format.fprintf ppf "%a:%a%s" Path.pp path line_range range
    (match side with `New -> "" | `Old -> " (old side)")

(* Where the lines at [path] and [range] are now, if they moved or changed. *)
let anchor ~path ~(range : Line_range.t) ppf : anchor -> unit =
  let lines (now : current_lines) : Line_range.t =
    { first = now.line_start; last = now.line_end }
  in
  let now_at ppf (now : current_lines) =
    Format.fprintf ppf ", now at %a:%a" Path.pp now.path line_range (lines now)
  in
  function
  | `Outdated -> Format.pp_print_string ppf ", outdated"
  | `Modified now -> Format.fprintf ppf ", modified%a" now_at now
  | `Current now ->
      if not (Path.equal now.path path && lines now = range) then now_at ppf now

let quote ppf text =
  String.split_on_char '\n' text
  |> list (fun ppf line -> Format.fprintf ppf "> %s" line) ppf

let suggestion ppf text = Format.fprintf ppf "suggestion:%a" (below quote) text

let comment ppf (c : comment) =
  Format.fprintf ppf "%a, %a:%a" author c.author Time.pp_minute c.created_at
    (below lines) c.body;
  below_if_any suggestion ppf c.suggestion

let addressed_in ppf =
  Option.iter (Format.fprintf ppf " in patchset %a" Patchset_no.pp)

let thread ppf (t : thread) =
  let range : Line_range.t = { first = t.line_start; last = t.line_end } in
  Format.fprintf ppf "Thread %a, %a%a: %a%a%a" Thread_no.pp t.n Thread_state.pp
    t.state addressed_in t.addressed_in
    (place ~path:t.path ~side:t.side)
    range on_patchset t.patchset
    (anchor ~path:t.path ~range)
    t.anchor;
  below quote ppf t.quoted;
  List.iter (below comment ppf) t.comments

let threads ppf = function
  | [] -> Format.pp_print_string ppf "No threads."
  | threads -> list ~pp_sep:blank_line thread ppf threads

let review_of_detail
    ({
       id;
       title;
       author;
       branch;
       base;
       state;
       latest_patchset;
       open_threads;
       addressed_threads;
       created_at;
       updated_at;
       pull_request;
       body;
       patchsets;
       batches = _;
       comments = _;
       threads = _;
       verdicts = _;
       valid_transitions = _;
     } :
      review_detail) : review =
  {
    id;
    title;
    author;
    branch;
    base;
    state;
    latest_patchset;
    open_threads;
    addressed_threads;
    created_at;
    updated_at;
    pull_request;
    body;
    patchsets;
  }

let review_detail ppf (r : review_detail) =
  review ppf (review_of_detail r);
  sections batch ppf r.batches;
  r.comments
  |> List.filter (fun (c : review_comment) -> Option.is_none c.batch)
  |> sections review_comment ppf;
  sections thread ppf r.threads

let thread_start ppf (s : thread_start) =
  let range : Line_range.t = { first = s.line_start; last = s.line_end } in
  Format.fprintf ppf "start a thread on %a%a"
    (place ~path:s.path ~side:s.side)
    range
    (anchor ~path:s.path ~range)
    s.anchor;
  below quote ppf s.quoted;
  below lines ppf s.body;
  below_if_any suggestion ppf s.suggestion

let reply ppf (r : reply) =
  Format.fprintf ppf "reply to thread %a" Thread_no.pp r.thread;
  below lines ppf r.body;
  below_if_any suggestion ppf r.suggestion

let state_change ppf (c : state_change) =
  Format.fprintf ppf "move thread %a to %a" Thread_no.pp c.thread
    Thread_state.pp c.state;
  below_if_any lines ppf (Option.bind c.body written)

let draft_action ppf : draft_action -> unit = function
  | `Start_thread s -> thread_start ppf s
  | `Reply r -> reply ppf r
  | `Set_state c -> state_change ppf c

let draft_entry ppf (e : draft_entry) =
  Format.fprintf ppf "Draft entry %a: %a" Draft_entry_id.pp e.id draft_action
    e.action

let draft ppf (d : draft) =
  match d.entries with
  | [] ->
      Format.fprintf ppf "Nothing drafted on review %a." Review_id.pp d.review
  | entries -> list ~pp_sep:blank_line draft_entry ppf entries

let conflict ppf (c : conflicting_change) =
  Format.fprintf ppf "Thread %a wasn't moved to %a: %a had moved it to %a"
    Thread_no.pp c.thread Thread_state.pp c.wanted author c.conflicted_with
    Thread_state.pp c.found

let failure ppf (f : failed_change) =
  Format.fprintf ppf
    "Moving thread %a to %a failed, so that stays in your draft: %s"
    Thread_no.pp f.thread Thread_state.pp f.wanted f.reason

let submitted ppf (s : submitted) =
  (match s.batch with
  | Some b -> batch ppf b
  | None -> Format.pp_print_string ppf "Submitted.");
  sections conflict ppf s.conflicts;
  sections failure ppf s.failures

let watch_event ppf : watch_event -> unit =
  let did ~review ~at who what =
    Format.fprintf ppf "#%a %a %s, %a" Review_id.pp review author who what
      Time.pp_minute at
  in
  let on_thread ~review ~at who what thread =
    did ~review ~at who
      (Format.asprintf "%s thread %a" what Thread_no.pp thread)
  in
  let moved what (e : thread_event) =
    on_thread ~review:e.review ~at:e.at e.author what e.thread
  in
  let judged what (e : verdict_event) =
    did ~review:e.review ~at:e.at e.author what
  in
  function
  | `Patchset { review; patchset = moved } ->
      Format.fprintf ppf "#%a %a" Review_id.pp review patchset moved
  | `Comment e ->
      on_thread ~review:e.review ~at:e.at e.author "commented on" e.thread;
      below lines ppf e.comment.body;
      below_if_any suggestion ppf e.comment.suggestion
  | `Addressed e -> moved "addressed" e
  | `Resolved e -> moved "resolved" e
  | `Reopened e -> moved "reopened" e
  | `Review_comment e ->
      did ~review:e.review ~at:e.at e.author "commented on the review";
      below lines ppf e.body
  | `Approved e -> judged "approved" e
  | `Changes_requested e -> judged "requested changes" e
  | `Closed e -> did ~review:e.review ~at:e.at e.author "closed the review"

let serving ppf ({ url } : serving) = Format.fprintf ppf "Serving at %s" url

let index_approval ppf ({ command; approved } : index_approval) =
  Format.fprintf ppf "%s: %s" (if approved then "Allowed" else "Denied") command

let index_permission ppf (permission : Indexes.permission) =
  match permission with
  | Allowed -> Format.pp_print_string ppf "allowed"
  | Denied _ ->
      Format.pp_print_string ppf
        "denied; run `git nit index allow` to let it run"
  | Unanswered _ ->
      Format.pp_print_string ppf
        "not allowed yet; run `git nit index allow` to let it run"

let index_command ppf ({ command; permission } : index_command) =
  Format.fprintf ppf "%s@\n" (Indexes.command_line command);
  match command with
  | From_file _ ->
      Format.fprintf ppf "Set in %a, %a" Path.pp Index_command.path
        index_permission permission
  | From_git_config _ ->
      Format.fprintf ppf "Set as %s in git config" Index_command.config_setting

let index_setup ppf ({ command = _; git_config } : Indexes.setup) =
  Format.pp_print_string ppf git_config

let index_errors ppf ({ files; files_with_errors; first } : index_errors) =
  Format.fprintf ppf
    "@\n\
     Names may be missing: the indexer found errors in %d of %a, first in %a: \
     %s"
    files_with_errors (count "file") files Path.pp first.path first.message

let indexed ppf ({ commit; files; occurrences; errors } : Indexes.indexed) =
  Format.fprintf ppf "Indexed %a: %a, %a%a" Oid.pp_short commit (count "file")
    files (count "occurrence") occurrences
    (Format.pp_print_option index_errors)
    errors

let location ppf ({ path; range = { start; end_ = _ } } : location) =
  Format.fprintf ppf "%a:%a:%a" Path.pp path Line.pp start.line Col.pp
    start.character

let locations ppf = function
  | [] -> Format.pp_print_string ppf "Nothing found."
  | locations -> list location ppf locations

let symbol_docs ppf ({ signature; documentation } : symbol_docs) =
  let signature = Option.map (fun (s : signature) -> s.text) signature in
  list ~pp_sep:blank_line lines ppf
    (Option.to_list signature @ Option.to_list documentation)

let hover ppf = function
  | [] -> Format.pp_print_string ppf "Nothing found."
  | docs -> list ~pp_sep:blank_line symbol_docs ppf docs

let error ppf e = Format.fprintf ppf "git-nit: %s" (Error.message e)
