(* Auto-generated from "api.atd" *)
[@@@ocaml.warning "-27-32-33-35-39"]

type verdict = Api_t.verdict

(** A moment, as RFC 3339 in UTC. *)
type time = Api_t.time

type thread_state = Api_t.thread_state

type side = Api_t.side

type thread_start = Api_t.thread_start = {
  path: string (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on. *);
  start: int (** The first line, 1-based. *);
  end_: int (** The last line, inclusive. *);
  quoted: string (** The lines as they were when it was drafted. *);
  body: string (** The first comment, as markdown. *);
  suggestion: string option
    (** Replacement text for the lines, if the comment proposes one. *)
}

(** A thread within its review; numbered from 1 in each review. *)
type thread_no = Api_t.thread_no

(**
  A revision within its review: 1 is the branch when the review was
  requested, and each later number is a new head of the branch.
*)
type revision_no = Api_t.revision_no

(** A review, unique in the repository; numbered from 1. *)
type review_id = Api_t.review_id

(** A comment, unique in the repository. *)
type comment_id = Api_t.comment_id

(** A person or agent, by the name they act under. *)
type author = Api_t.author

type comment = Api_t.comment = {
  id: comment_id (** The comment's id. *);
  author: author (** Who wrote it. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the comment proposes one.
    *);
  created_at: time
    (** When it was published: when the batch it came in was submitted. *)
}

type anchor = Api_t.anchor

type thread = Api_t.thread = {
  review: review_id (** The review it is on. *);
  n: thread_no (** The thread's number in its review. *);
  revision: revision_no
    (** The revision it was started on; its lines refer to that revision. *);
  path: string (** The file, relative to the repository root. *);
  side: side (** Which side of the diff the lines are on. *);
  start: int (** The first line, 1-based. *);
  end_: int (** The last line, inclusive. *);
  quoted: string (** The lines as they were when the thread started. *);
  created_by: author (** Who started it. *);
  created_at: time
    (**
      When it was published: when the batch that started it was submitted.
    *);
  anchor: anchor
    (** Whether the quoted lines still match the latest revision. *);
  state: thread_state (** The state everyone sees, from submitted batches. *);
  addressed_in: revision_no option
    (** When addressed: the revision the author says deals with it. *);
  comments: comment list
    (** The comments the viewer can see, oldest first. *)
}

(** An entry in someone's draft, unique in the repository. *)
type draft_entry_id = Api_t.draft_entry_id

type conflicting_change = Api_t.conflicting_change = {
  entry: draft_entry_id (** The draft entry it came from. *);
  thread: thread_no (** The thread. *);
  wanted: thread_state (** The state the entry asked for. *);
  found: thread_state (** The state the thread was in at submit. *);
  conflicted_with: author
    (**
      Who made the latest change to the thread: the one this conflicts with.
    *)
}

(**
  A batch within its review; numbered from 1 in each review, in the order
  they were submitted.
*)
type batch_no = Api_t.batch_no

type batch = Api_t.batch = {
  n: batch_no (** The batch's number in its review. *);
  author: author (** Who submitted it. *);
  verdict: verdict (** What it says about the review as a whole. *);
  body: string option (** A note on the review as a whole. *);
  revision: revision_no (** The latest revision when it was submitted. *);
  threads: thread_no list
    (** The threads it has comments or state changes on. *);
  submitted_at: time (** When it was submitted. *)
}

type submitted = Api_t.submitted = {
  batch: batch (** The batch the draft became. *);
  conflicts: conflicting_change list
    (**
      State changes that could not be applied; empty when everything applied.
    *)
}

type state_change = Api_t.state_change = {
  thread: thread_no (** The thread to change. *);
  state: thread_state (** The state to move it to. *);
  body: string option (** A comment posted with the change, as markdown. *)
}

(** A git commit id, in full. *)
type oid = Api_t.oid

type revision = Api_t.revision = {
  n: revision_no (** Which revision this is. *);
  base: oid
    (**
      The merge base of the branch and the review's base branch at this
      revision: what the Old side shows.
    *);
  head: oid (** The branch head at this revision: what the New side shows. *);
  seen_at: time (** When git-nit saw the branch move here. *)
}

type revision_event = Api_t.revision_event = {
  review: review_id (** The review whose branch moved. *);
  revision: revision (** The new revision. *)
}

type review_state = Api_t.review_state

type review_summary = Api_t.review_summary = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_revision: revision_no
    (** The newest revision; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *)
}

type review_detail = Api_t.review_detail = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_revision: revision_no
    (** The newest revision; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *);
  body: string (** The longer description; may be empty. *);
  revisions: revision list (** Every revision, oldest first. *);
  batches: batch list (** Every submitted batch, oldest first. *);
  threads: thread list (** Every thread the viewer can see, by number. *)
}

type review = Api_t.review = {
  id: review_id (** The review's id. *);
  title: string (** One line saying what the change is. *);
  author: author
    (** Who requested the review; everyone else is a reviewer. *);
  branch: string (** The branch under review. *);
  base: string (** The branch it would merge into, e.g. main. *);
  state: review_state (** Where the review is. *);
  latest_revision: revision_no
    (** The newest revision; new threads go on it. *);
  open_threads: int (** Threads waiting for the author. *);
  addressed_threads: int (** Threads waiting for a reviewer. *);
  body: string (** The longer description; may be empty. *);
  revisions: revision list (** Every revision, oldest first. *)
}

type reply = Api_t.reply = {
  thread: thread_no (** The thread replied to. *);
  body: string (** The text, as markdown. *);
  suggestion: string option
    (**
      Replacement text for the thread's lines, if the reply proposes one.
    *)
}

type closed_event = Api_t.closed_event = {
  review: review_id (** The review that was closed. *)
}

type batch_event = Api_t.batch_event = {
  review: review_id (** The review it was submitted on. *);
  batch: batch (** The batch. *);
  threads: thread list (** The threads the batch touched, as they are now. *)
}

type event = Api_t.event

type draft_action = Api_t.draft_action

type draft_entry = Api_t.draft_entry = {
  id: draft_entry_id (** The entry's id, for discarding it. *);
  revision: revision_no
    (**
      The latest revision when it was drafted. A new thread is anchored to
      it; an addressed thread names it as the fix.
    *);
  drafted_at: time (** When it was drafted. *);
  action: draft_action (** What submitting it does. *)
}

type draft = Api_t.draft = {
  review: review_id (** The review it is on. *);
  author: author (** Whose draft it is. *);
  entries: draft_entry list
    (** The entries, in the order they will be applied. *)
}

let write_verdict = (
  fun ob x ->
    match x with
      | `Comment -> Buffer.add_string ob "\"comment\""
      | `Approve -> Buffer.add_string ob "\"approve\""
      | `Request_changes -> Buffer.add_string ob "\"request_changes\""
)
let string_of_verdict ?(len = 1024) x =
  let ob = Buffer.create len in
  write_verdict ob x;
  Buffer.contents ob
let read_verdict = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
      | `Double_quote -> (
          match Yojson.Safe.finish_string p lb with
            | "comment" ->
              `Comment
            | "approve" ->
              `Approve
            | "request_changes" ->
              `Request_changes
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
      | `Square_bracket -> (
          match Atdgen_runtime.Oj_run.read_string p lb with
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
)
let verdict_of_string s =
  read_verdict (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_ea5f3d5 = (
  fun ob x -> (
    let x = ( Ids.Time.unwrap ) x in (
      Yojson.Safe.write_string
    ) ob x)
)
let string_of__x_ea5f3d5 ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_ea5f3d5 ob x;
  Buffer.contents ob
let read__x_ea5f3d5 = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_string
    ) p lb in
    ( Ids.Time.wrap ) x
)
let _x_ea5f3d5_of_string s =
  read__x_ea5f3d5 (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_time = (
  write__x_ea5f3d5
)
let string_of_time ?(len = 1024) x =
  let ob = Buffer.create len in
  write_time ob x;
  Buffer.contents ob
let read_time = (
  read__x_ea5f3d5
)
let time_of_string s =
  read_time (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_thread_state = (
  fun ob x ->
    match x with
      | `Open -> Buffer.add_string ob "\"open\""
      | `Addressed -> Buffer.add_string ob "\"addressed\""
      | `Resolved -> Buffer.add_string ob "\"resolved\""
)
let string_of_thread_state ?(len = 1024) x =
  let ob = Buffer.create len in
  write_thread_state ob x;
  Buffer.contents ob
let read_thread_state = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
      | `Double_quote -> (
          match Yojson.Safe.finish_string p lb with
            | "open" ->
              `Open
            | "addressed" ->
              `Addressed
            | "resolved" ->
              `Resolved
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
      | `Square_bracket -> (
          match Atdgen_runtime.Oj_run.read_string p lb with
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
)
let thread_state_of_string s =
  read_thread_state (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_side = (
  fun ob x ->
    match x with
      | `Old -> Buffer.add_string ob "\"old\""
      | `New -> Buffer.add_string ob "\"new\""
)
let string_of_side ?(len = 1024) x =
  let ob = Buffer.create len in
  write_side ob x;
  Buffer.contents ob
let read_side = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
      | `Double_quote -> (
          match Yojson.Safe.finish_string p lb with
            | "old" ->
              `Old
            | "new" ->
              `New
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
      | `Square_bracket -> (
          match Atdgen_runtime.Oj_run.read_string p lb with
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
)
let side_of_string s =
  read_side (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__string_option = (
  Atdgen_runtime.Oj_run.write_std_option (
    Yojson.Safe.write_string
  )
)
let string_of__string_option ?(len = 1024) x =
  let ob = Buffer.create len in
  write__string_option ob x;
  Buffer.contents ob
let read__string_option = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
      | `Double_quote -> (
          match Yojson.Safe.finish_string p lb with
            | "None" ->
              (None : _ option)
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
      | `Square_bracket -> (
          match Atdgen_runtime.Oj_run.read_string p lb with
            | "Some" ->
              Yojson.Safe.read_space p lb;
              Yojson.Safe.read_comma p lb;
              Yojson.Safe.read_space p lb;
              let x = (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              in
              Yojson.Safe.read_space p lb;
              Yojson.Safe.read_rbr p lb;
              (Some x : _ option)
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
)
let _string_option_of_string s =
  read__string_option (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_thread_start : _ -> thread_start -> _ = (
  fun ob (x : thread_start) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"path\":";
    (
      Yojson.Safe.write_string
    )
      ob x.path;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"side\":";
    (
      write_side
    )
      ob x.side;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"start\":";
    (
      Yojson.Safe.write_int
    )
      ob x.start;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"end\":";
    (
      Yojson.Safe.write_int
    )
      ob x.end_;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"quoted\":";
    (
      Yojson.Safe.write_string
    )
      ob x.quoted;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"body\":";
    (
      Yojson.Safe.write_string
    )
      ob x.body;
    (match x.suggestion with None -> () | Some x ->
      if !is_first then
        is_first := false
      else
        Buffer.add_char ob ',';
        Buffer.add_string ob "\"suggestion\":";
      (
        Yojson.Safe.write_string
      )
        ob x;
    );
    Buffer.add_char ob '}';
)
let string_of_thread_start ?(len = 1024) x =
  let ob = Buffer.create len in
  write_thread_start ob x;
  Buffer.contents ob
let read_thread_start = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_path = ref (None) in
    let field_side = ref (None) in
    let field_start = ref (None) in
    let field_end_ = ref (None) in
    let field_quoted = ref (None) in
    let field_body = ref (None) in
    let field_suggestion = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 3 -> (
                if String.unsafe_get s pos = 'e' && String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 'd' then (
                  3
                )
                else (
                  -1
                )
              )
            | 4 -> (
                match String.unsafe_get s pos with
                  | 'b' -> (
                      if String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                        5
                      )
                      else (
                        -1
                      )
                    )
                  | 'p' -> (
                      if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' then (
                        0
                      )
                      else (
                        -1
                      )
                    )
                  | 's' -> (
                      if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'e' then (
                        1
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 5 -> (
                if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 't' then (
                  2
                )
                else (
                  -1
                )
              )
            | 6 -> (
                if String.unsafe_get s pos = 'q' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'o' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'd' then (
                  4
                )
                else (
                  -1
                )
              )
            | 10 -> (
                if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'g' && String.unsafe_get s (pos+3) = 'g' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'i' && String.unsafe_get s (pos+8) = 'o' && String.unsafe_get s (pos+9) = 'n' then (
                  6
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_path := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 1 ->
            field_side := (
              Some (
                (
                  read_side
                ) p lb
              )
            );
          | 2 ->
            field_start := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 3 ->
            field_end_ := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 4 ->
            field_quoted := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 5 ->
            field_body := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 6 ->
            if not (Yojson.Safe.read_null_if_possible p lb) then (
              field_suggestion := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            )
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 3 -> (
                  if String.unsafe_get s pos = 'e' && String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 'd' then (
                    3
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  match String.unsafe_get s pos with
                    | 'b' -> (
                        if String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                          5
                        )
                        else (
                          -1
                        )
                      )
                    | 'p' -> (
                        if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' then (
                          0
                        )
                        else (
                          -1
                        )
                      )
                    | 's' -> (
                        if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'e' then (
                          1
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 5 -> (
                  if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 't' then (
                    2
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  if String.unsafe_get s pos = 'q' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'o' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'd' then (
                    4
                  )
                  else (
                    -1
                  )
                )
              | 10 -> (
                  if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'g' && String.unsafe_get s (pos+3) = 'g' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'i' && String.unsafe_get s (pos+8) = 'o' && String.unsafe_get s (pos+9) = 'n' then (
                    6
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_path := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 1 ->
              field_side := (
                Some (
                  (
                    read_side
                  ) p lb
                )
              );
            | 2 ->
              field_start := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 3 ->
              field_end_ := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 4 ->
              field_quoted := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 5 ->
              field_body := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 6 ->
              if not (Yojson.Safe.read_null_if_possible p lb) then (
                field_suggestion := (
                  Some (
                    (
                      Atdgen_runtime.Oj_run.read_string
                    ) p lb
                  )
                );
              )
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            path = (match !field_path with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "path");
            side = (match !field_side with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "side");
            start = (match !field_start with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "start");
            end_ = (match !field_end_ with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "end_");
            quoted = (match !field_quoted with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "quoted");
            body = (match !field_body with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "body");
            suggestion = !field_suggestion;
          }
         : thread_start)
      )
)
let thread_start_of_string s =
  read_thread_start (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_dcf6d4b = (
  fun ob x -> (
    let x = ( Ids.Thread_no.unwrap ) x in (
      Yojson.Safe.write_int
    ) ob x)
)
let string_of__x_dcf6d4b ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_dcf6d4b ob x;
  Buffer.contents ob
let read__x_dcf6d4b = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_int
    ) p lb in
    ( Ids.Thread_no.wrap ) x
)
let _x_dcf6d4b_of_string s =
  read__x_dcf6d4b (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_thread_no = (
  write__x_dcf6d4b
)
let string_of_thread_no ?(len = 1024) x =
  let ob = Buffer.create len in
  write_thread_no ob x;
  Buffer.contents ob
let read_thread_no = (
  read__x_dcf6d4b
)
let thread_no_of_string s =
  read_thread_no (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_646d41b = (
  fun ob x -> (
    let x = ( Ids.Revision_no.unwrap ) x in (
      Yojson.Safe.write_int
    ) ob x)
)
let string_of__x_646d41b ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_646d41b ob x;
  Buffer.contents ob
let read__x_646d41b = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_int
    ) p lb in
    ( Ids.Revision_no.wrap ) x
)
let _x_646d41b_of_string s =
  read__x_646d41b (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_revision_no = (
  write__x_646d41b
)
let string_of_revision_no ?(len = 1024) x =
  let ob = Buffer.create len in
  write_revision_no ob x;
  Buffer.contents ob
let read_revision_no = (
  read__x_646d41b
)
let revision_no_of_string s =
  read_revision_no (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_0869327 = (
  fun ob x -> (
    let x = ( Ids.Review_id.unwrap ) x in (
      Yojson.Safe.write_int
    ) ob x)
)
let string_of__x_0869327 ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_0869327 ob x;
  Buffer.contents ob
let read__x_0869327 = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_int
    ) p lb in
    ( Ids.Review_id.wrap ) x
)
let _x_0869327_of_string s =
  read__x_0869327 (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_review_id = (
  write__x_0869327
)
let string_of_review_id ?(len = 1024) x =
  let ob = Buffer.create len in
  write_review_id ob x;
  Buffer.contents ob
let read_review_id = (
  read__x_0869327
)
let review_id_of_string s =
  read_review_id (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_5859424 = (
  fun ob x -> (
    let x = ( Ids.Comment_id.unwrap ) x in (
      Yojson.Safe.write_int
    ) ob x)
)
let string_of__x_5859424 ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_5859424 ob x;
  Buffer.contents ob
let read__x_5859424 = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_int
    ) p lb in
    ( Ids.Comment_id.wrap ) x
)
let _x_5859424_of_string s =
  read__x_5859424 (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_comment_id = (
  write__x_5859424
)
let string_of_comment_id ?(len = 1024) x =
  let ob = Buffer.create len in
  write_comment_id ob x;
  Buffer.contents ob
let read_comment_id = (
  read__x_5859424
)
let comment_id_of_string s =
  read_comment_id (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_7c0daec = (
  fun ob x -> (
    let x = ( Ids.Author.unwrap ) x in (
      Yojson.Safe.write_string
    ) ob x)
)
let string_of__x_7c0daec ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_7c0daec ob x;
  Buffer.contents ob
let read__x_7c0daec = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_string
    ) p lb in
    ( Ids.Author.wrap ) x
)
let _x_7c0daec_of_string s =
  read__x_7c0daec (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_author = (
  write__x_7c0daec
)
let string_of_author ?(len = 1024) x =
  let ob = Buffer.create len in
  write_author ob x;
  Buffer.contents ob
let read_author = (
  read__x_7c0daec
)
let author_of_string s =
  read_author (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_comment : _ -> comment -> _ = (
  fun ob (x : comment) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"id\":";
    (
      write_comment_id
    )
      ob x.id;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"author\":";
    (
      write_author
    )
      ob x.author;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"body\":";
    (
      Yojson.Safe.write_string
    )
      ob x.body;
    (match x.suggestion with None -> () | Some x ->
      if !is_first then
        is_first := false
      else
        Buffer.add_char ob ',';
        Buffer.add_string ob "\"suggestion\":";
      (
        Yojson.Safe.write_string
      )
        ob x;
    );
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"created_at\":";
    (
      write_time
    )
      ob x.created_at;
    Buffer.add_char ob '}';
)
let string_of_comment ?(len = 1024) x =
  let ob = Buffer.create len in
  write_comment ob x;
  Buffer.contents ob
let read_comment = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_id = ref (None) in
    let field_author = ref (None) in
    let field_body = ref (None) in
    let field_suggestion = ref (None) in
    let field_created_at = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 2 -> (
                if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                  0
                )
                else (
                  -1
                )
              )
            | 4 -> (
                if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                  2
                )
                else (
                  -1
                )
              )
            | 6 -> (
                if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                  1
                )
                else (
                  -1
                )
              )
            | 10 -> (
                match String.unsafe_get s pos with
                  | 'c' -> (
                      if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'a' && String.unsafe_get s (pos+4) = 't' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 'd' && String.unsafe_get s (pos+7) = '_' && String.unsafe_get s (pos+8) = 'a' && String.unsafe_get s (pos+9) = 't' then (
                        4
                      )
                      else (
                        -1
                      )
                    )
                  | 's' -> (
                      if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'g' && String.unsafe_get s (pos+3) = 'g' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'i' && String.unsafe_get s (pos+8) = 'o' && String.unsafe_get s (pos+9) = 'n' then (
                        3
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_id := (
              Some (
                (
                  read_comment_id
                ) p lb
              )
            );
          | 1 ->
            field_author := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | 2 ->
            field_body := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 3 ->
            if not (Yojson.Safe.read_null_if_possible p lb) then (
              field_suggestion := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            )
          | 4 ->
            field_created_at := (
              Some (
                (
                  read_time
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 2 -> (
                  if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                    2
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | 10 -> (
                  match String.unsafe_get s pos with
                    | 'c' -> (
                        if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'a' && String.unsafe_get s (pos+4) = 't' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 'd' && String.unsafe_get s (pos+7) = '_' && String.unsafe_get s (pos+8) = 'a' && String.unsafe_get s (pos+9) = 't' then (
                          4
                        )
                        else (
                          -1
                        )
                      )
                    | 's' -> (
                        if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'g' && String.unsafe_get s (pos+3) = 'g' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'i' && String.unsafe_get s (pos+8) = 'o' && String.unsafe_get s (pos+9) = 'n' then (
                          3
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_id := (
                Some (
                  (
                    read_comment_id
                  ) p lb
                )
              );
            | 1 ->
              field_author := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | 2 ->
              field_body := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 3 ->
              if not (Yojson.Safe.read_null_if_possible p lb) then (
                field_suggestion := (
                  Some (
                    (
                      Atdgen_runtime.Oj_run.read_string
                    ) p lb
                  )
                );
              )
            | 4 ->
              field_created_at := (
                Some (
                  (
                    read_time
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            id = (match !field_id with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "id");
            author = (match !field_author with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "author");
            body = (match !field_body with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "body");
            suggestion = !field_suggestion;
            created_at = (match !field_created_at with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "created_at");
          }
         : comment)
      )
)
let comment_of_string s =
  read_comment (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_anchor = (
  fun ob x ->
    match x with
      | `Current -> Buffer.add_string ob "\"current\""
      | `Outdated -> Buffer.add_string ob "\"outdated\""
)
let string_of_anchor ?(len = 1024) x =
  let ob = Buffer.create len in
  write_anchor ob x;
  Buffer.contents ob
let read_anchor = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
      | `Double_quote -> (
          match Yojson.Safe.finish_string p lb with
            | "current" ->
              `Current
            | "outdated" ->
              `Outdated
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
      | `Square_bracket -> (
          match Atdgen_runtime.Oj_run.read_string p lb with
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
)
let anchor_of_string s =
  read_anchor (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__revision_no_option = (
  Atdgen_runtime.Oj_run.write_std_option (
    write_revision_no
  )
)
let string_of__revision_no_option ?(len = 1024) x =
  let ob = Buffer.create len in
  write__revision_no_option ob x;
  Buffer.contents ob
let read__revision_no_option = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
      | `Double_quote -> (
          match Yojson.Safe.finish_string p lb with
            | "None" ->
              (None : _ option)
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
      | `Square_bracket -> (
          match Atdgen_runtime.Oj_run.read_string p lb with
            | "Some" ->
              Yojson.Safe.read_space p lb;
              Yojson.Safe.read_comma p lb;
              Yojson.Safe.read_space p lb;
              let x = (
                  read_revision_no
                ) p lb
              in
              Yojson.Safe.read_space p lb;
              Yojson.Safe.read_rbr p lb;
              (Some x : _ option)
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
)
let _revision_no_option_of_string s =
  read__revision_no_option (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__comment_list = (
  Atdgen_runtime.Oj_run.write_list (
    write_comment
  )
)
let string_of__comment_list ?(len = 1024) x =
  let ob = Buffer.create len in
  write__comment_list ob x;
  Buffer.contents ob
let read__comment_list = (
  Atdgen_runtime.Oj_run.read_list (
    read_comment
  )
)
let _comment_list_of_string s =
  read__comment_list (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_thread : _ -> thread -> _ = (
  fun ob (x : thread) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"review\":";
    (
      write_review_id
    )
      ob x.review;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"n\":";
    (
      write_thread_no
    )
      ob x.n;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"revision\":";
    (
      write_revision_no
    )
      ob x.revision;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"path\":";
    (
      Yojson.Safe.write_string
    )
      ob x.path;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"side\":";
    (
      write_side
    )
      ob x.side;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"start\":";
    (
      Yojson.Safe.write_int
    )
      ob x.start;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"end\":";
    (
      Yojson.Safe.write_int
    )
      ob x.end_;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"quoted\":";
    (
      Yojson.Safe.write_string
    )
      ob x.quoted;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"created_by\":";
    (
      write_author
    )
      ob x.created_by;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"created_at\":";
    (
      write_time
    )
      ob x.created_at;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"anchor\":";
    (
      write_anchor
    )
      ob x.anchor;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"state\":";
    (
      write_thread_state
    )
      ob x.state;
    (match x.addressed_in with None -> () | Some x ->
      if !is_first then
        is_first := false
      else
        Buffer.add_char ob ',';
        Buffer.add_string ob "\"addressed_in\":";
      (
        write_revision_no
      )
        ob x;
    );
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"comments\":";
    (
      write__comment_list
    )
      ob x.comments;
    Buffer.add_char ob '}';
)
let string_of_thread ?(len = 1024) x =
  let ob = Buffer.create len in
  write_thread ob x;
  Buffer.contents ob
let read_thread = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_review = ref (None) in
    let field_n = ref (None) in
    let field_revision = ref (None) in
    let field_path = ref (None) in
    let field_side = ref (None) in
    let field_start = ref (None) in
    let field_end_ = ref (None) in
    let field_quoted = ref (None) in
    let field_created_by = ref (None) in
    let field_created_at = ref (None) in
    let field_anchor = ref (None) in
    let field_state = ref (None) in
    let field_addressed_in = ref (None) in
    let field_comments = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 1 -> (
                if String.unsafe_get s pos = 'n' then (
                  1
                )
                else (
                  -1
                )
              )
            | 3 -> (
                if String.unsafe_get s pos = 'e' && String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 'd' then (
                  6
                )
                else (
                  -1
                )
              )
            | 4 -> (
                match String.unsafe_get s pos with
                  | 'p' -> (
                      if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' then (
                        3
                      )
                      else (
                        -1
                      )
                    )
                  | 's' -> (
                      if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'e' then (
                        4
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 5 -> (
                if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' then (
                  match String.unsafe_get s (pos+3) with
                    | 'r' -> (
                        if String.unsafe_get s (pos+4) = 't' then (
                          5
                        )
                        else (
                          -1
                        )
                      )
                    | 't' -> (
                        if String.unsafe_get s (pos+4) = 'e' then (
                          11
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
                else (
                  -1
                )
              )
            | 6 -> (
                match String.unsafe_get s pos with
                  | 'a' -> (
                      if String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 'c' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                        10
                      )
                      else (
                        -1
                      )
                    )
                  | 'q' -> (
                      if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'o' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'd' then (
                        7
                      )
                      else (
                        -1
                      )
                    )
                  | 'r' -> (
                      if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                        0
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 8 -> (
                match String.unsafe_get s pos with
                  | 'c' -> (
                      if String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'm' && String.unsafe_get s (pos+3) = 'm' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'n' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 's' then (
                        13
                      )
                      else (
                        -1
                      )
                    )
                  | 'r' -> (
                      if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                        2
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 10 -> (
                if String.unsafe_get s pos = 'c' && String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'a' && String.unsafe_get s (pos+4) = 't' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 'd' && String.unsafe_get s (pos+7) = '_' then (
                  match String.unsafe_get s (pos+8) with
                    | 'a' -> (
                        if String.unsafe_get s (pos+9) = 't' then (
                          9
                        )
                        else (
                          -1
                        )
                      )
                    | 'b' -> (
                        if String.unsafe_get s (pos+9) = 'y' then (
                          8
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
                else (
                  -1
                )
              )
            | 12 -> (
                if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 'n' then (
                  12
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_review := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | 1 ->
            field_n := (
              Some (
                (
                  read_thread_no
                ) p lb
              )
            );
          | 2 ->
            field_revision := (
              Some (
                (
                  read_revision_no
                ) p lb
              )
            );
          | 3 ->
            field_path := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 4 ->
            field_side := (
              Some (
                (
                  read_side
                ) p lb
              )
            );
          | 5 ->
            field_start := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 6 ->
            field_end_ := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 7 ->
            field_quoted := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 8 ->
            field_created_by := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | 9 ->
            field_created_at := (
              Some (
                (
                  read_time
                ) p lb
              )
            );
          | 10 ->
            field_anchor := (
              Some (
                (
                  read_anchor
                ) p lb
              )
            );
          | 11 ->
            field_state := (
              Some (
                (
                  read_thread_state
                ) p lb
              )
            );
          | 12 ->
            if not (Yojson.Safe.read_null_if_possible p lb) then (
              field_addressed_in := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            )
          | 13 ->
            field_comments := (
              Some (
                (
                  read__comment_list
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 1 -> (
                  if String.unsafe_get s pos = 'n' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | 3 -> (
                  if String.unsafe_get s pos = 'e' && String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 'd' then (
                    6
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  match String.unsafe_get s pos with
                    | 'p' -> (
                        if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' then (
                          3
                        )
                        else (
                          -1
                        )
                      )
                    | 's' -> (
                        if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'e' then (
                          4
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 5 -> (
                  if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' then (
                    match String.unsafe_get s (pos+3) with
                      | 'r' -> (
                          if String.unsafe_get s (pos+4) = 't' then (
                            5
                          )
                          else (
                            -1
                          )
                        )
                      | 't' -> (
                          if String.unsafe_get s (pos+4) = 'e' then (
                            11
                          )
                          else (
                            -1
                          )
                        )
                      | _ -> (
                          -1
                        )
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  match String.unsafe_get s pos with
                    | 'a' -> (
                        if String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 'c' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                          10
                        )
                        else (
                          -1
                        )
                      )
                    | 'q' -> (
                        if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'o' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'd' then (
                          7
                        )
                        else (
                          -1
                        )
                      )
                    | 'r' -> (
                        if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                          0
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 8 -> (
                  match String.unsafe_get s pos with
                    | 'c' -> (
                        if String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'm' && String.unsafe_get s (pos+3) = 'm' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'n' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 's' then (
                          13
                        )
                        else (
                          -1
                        )
                      )
                    | 'r' -> (
                        if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                          2
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 10 -> (
                  if String.unsafe_get s pos = 'c' && String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'a' && String.unsafe_get s (pos+4) = 't' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 'd' && String.unsafe_get s (pos+7) = '_' then (
                    match String.unsafe_get s (pos+8) with
                      | 'a' -> (
                          if String.unsafe_get s (pos+9) = 't' then (
                            9
                          )
                          else (
                            -1
                          )
                        )
                      | 'b' -> (
                          if String.unsafe_get s (pos+9) = 'y' then (
                            8
                          )
                          else (
                            -1
                          )
                        )
                      | _ -> (
                          -1
                        )
                  )
                  else (
                    -1
                  )
                )
              | 12 -> (
                  if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 'n' then (
                    12
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_review := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | 1 ->
              field_n := (
                Some (
                  (
                    read_thread_no
                  ) p lb
                )
              );
            | 2 ->
              field_revision := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            | 3 ->
              field_path := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 4 ->
              field_side := (
                Some (
                  (
                    read_side
                  ) p lb
                )
              );
            | 5 ->
              field_start := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 6 ->
              field_end_ := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 7 ->
              field_quoted := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 8 ->
              field_created_by := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | 9 ->
              field_created_at := (
                Some (
                  (
                    read_time
                  ) p lb
                )
              );
            | 10 ->
              field_anchor := (
                Some (
                  (
                    read_anchor
                  ) p lb
                )
              );
            | 11 ->
              field_state := (
                Some (
                  (
                    read_thread_state
                  ) p lb
                )
              );
            | 12 ->
              if not (Yojson.Safe.read_null_if_possible p lb) then (
                field_addressed_in := (
                  Some (
                    (
                      read_revision_no
                    ) p lb
                  )
                );
              )
            | 13 ->
              field_comments := (
                Some (
                  (
                    read__comment_list
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            review = (match !field_review with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "review");
            n = (match !field_n with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "n");
            revision = (match !field_revision with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "revision");
            path = (match !field_path with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "path");
            side = (match !field_side with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "side");
            start = (match !field_start with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "start");
            end_ = (match !field_end_ with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "end_");
            quoted = (match !field_quoted with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "quoted");
            created_by = (match !field_created_by with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "created_by");
            created_at = (match !field_created_at with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "created_at");
            anchor = (match !field_anchor with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "anchor");
            state = (match !field_state with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "state");
            addressed_in = !field_addressed_in;
            comments = (match !field_comments with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "comments");
          }
         : thread)
      )
)
let thread_of_string s =
  read_thread (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_f928870 = (
  fun ob x -> (
    let x = ( Ids.Draft_entry_id.unwrap ) x in (
      Yojson.Safe.write_int
    ) ob x)
)
let string_of__x_f928870 ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_f928870 ob x;
  Buffer.contents ob
let read__x_f928870 = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_int
    ) p lb in
    ( Ids.Draft_entry_id.wrap ) x
)
let _x_f928870_of_string s =
  read__x_f928870 (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_draft_entry_id = (
  write__x_f928870
)
let string_of_draft_entry_id ?(len = 1024) x =
  let ob = Buffer.create len in
  write_draft_entry_id ob x;
  Buffer.contents ob
let read_draft_entry_id = (
  read__x_f928870
)
let draft_entry_id_of_string s =
  read_draft_entry_id (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_conflicting_change : _ -> conflicting_change -> _ = (
  fun ob (x : conflicting_change) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"entry\":";
    (
      write_draft_entry_id
    )
      ob x.entry;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"thread\":";
    (
      write_thread_no
    )
      ob x.thread;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"wanted\":";
    (
      write_thread_state
    )
      ob x.wanted;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"found\":";
    (
      write_thread_state
    )
      ob x.found;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"conflicted_with\":";
    (
      write_author
    )
      ob x.conflicted_with;
    Buffer.add_char ob '}';
)
let string_of_conflicting_change ?(len = 1024) x =
  let ob = Buffer.create len in
  write_conflicting_change ob x;
  Buffer.contents ob
let read_conflicting_change = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_entry = ref (None) in
    let field_thread = ref (None) in
    let field_wanted = ref (None) in
    let field_found = ref (None) in
    let field_conflicted_with = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 5 -> (
                match String.unsafe_get s pos with
                  | 'e' -> (
                      if String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'y' then (
                        0
                      )
                      else (
                        -1
                      )
                    )
                  | 'f' -> (
                      if String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'u' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'd' then (
                        3
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 6 -> (
                match String.unsafe_get s pos with
                  | 't' -> (
                      if String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' then (
                        1
                      )
                      else (
                        -1
                      )
                    )
                  | 'w' -> (
                      if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 'n' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'd' then (
                        2
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 15 -> (
                if String.unsafe_get s pos = 'c' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'n' && String.unsafe_get s (pos+3) = 'f' && String.unsafe_get s (pos+4) = 'l' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'c' && String.unsafe_get s (pos+7) = 't' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'd' && String.unsafe_get s (pos+10) = '_' && String.unsafe_get s (pos+11) = 'w' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 't' && String.unsafe_get s (pos+14) = 'h' then (
                  4
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_entry := (
              Some (
                (
                  read_draft_entry_id
                ) p lb
              )
            );
          | 1 ->
            field_thread := (
              Some (
                (
                  read_thread_no
                ) p lb
              )
            );
          | 2 ->
            field_wanted := (
              Some (
                (
                  read_thread_state
                ) p lb
              )
            );
          | 3 ->
            field_found := (
              Some (
                (
                  read_thread_state
                ) p lb
              )
            );
          | 4 ->
            field_conflicted_with := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 5 -> (
                  match String.unsafe_get s pos with
                    | 'e' -> (
                        if String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'y' then (
                          0
                        )
                        else (
                          -1
                        )
                      )
                    | 'f' -> (
                        if String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'u' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'd' then (
                          3
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 6 -> (
                  match String.unsafe_get s pos with
                    | 't' -> (
                        if String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' then (
                          1
                        )
                        else (
                          -1
                        )
                      )
                    | 'w' -> (
                        if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 'n' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'd' then (
                          2
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 15 -> (
                  if String.unsafe_get s pos = 'c' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'n' && String.unsafe_get s (pos+3) = 'f' && String.unsafe_get s (pos+4) = 'l' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'c' && String.unsafe_get s (pos+7) = 't' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'd' && String.unsafe_get s (pos+10) = '_' && String.unsafe_get s (pos+11) = 'w' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 't' && String.unsafe_get s (pos+14) = 'h' then (
                    4
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_entry := (
                Some (
                  (
                    read_draft_entry_id
                  ) p lb
                )
              );
            | 1 ->
              field_thread := (
                Some (
                  (
                    read_thread_no
                  ) p lb
                )
              );
            | 2 ->
              field_wanted := (
                Some (
                  (
                    read_thread_state
                  ) p lb
                )
              );
            | 3 ->
              field_found := (
                Some (
                  (
                    read_thread_state
                  ) p lb
                )
              );
            | 4 ->
              field_conflicted_with := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            entry = (match !field_entry with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "entry");
            thread = (match !field_thread with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "thread");
            wanted = (match !field_wanted with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "wanted");
            found = (match !field_found with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "found");
            conflicted_with = (match !field_conflicted_with with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "conflicted_with");
          }
         : conflicting_change)
      )
)
let conflicting_change_of_string s =
  read_conflicting_change (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_d02c3b8 = (
  fun ob x -> (
    let x = ( Ids.Batch_no.unwrap ) x in (
      Yojson.Safe.write_int
    ) ob x)
)
let string_of__x_d02c3b8 ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_d02c3b8 ob x;
  Buffer.contents ob
let read__x_d02c3b8 = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_int
    ) p lb in
    ( Ids.Batch_no.wrap ) x
)
let _x_d02c3b8_of_string s =
  read__x_d02c3b8 (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_batch_no = (
  write__x_d02c3b8
)
let string_of_batch_no ?(len = 1024) x =
  let ob = Buffer.create len in
  write_batch_no ob x;
  Buffer.contents ob
let read_batch_no = (
  read__x_d02c3b8
)
let batch_no_of_string s =
  read_batch_no (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__thread_no_list = (
  Atdgen_runtime.Oj_run.write_list (
    write_thread_no
  )
)
let string_of__thread_no_list ?(len = 1024) x =
  let ob = Buffer.create len in
  write__thread_no_list ob x;
  Buffer.contents ob
let read__thread_no_list = (
  Atdgen_runtime.Oj_run.read_list (
    read_thread_no
  )
)
let _thread_no_list_of_string s =
  read__thread_no_list (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_batch : _ -> batch -> _ = (
  fun ob (x : batch) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"n\":";
    (
      write_batch_no
    )
      ob x.n;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"author\":";
    (
      write_author
    )
      ob x.author;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"verdict\":";
    (
      write_verdict
    )
      ob x.verdict;
    (match x.body with None -> () | Some x ->
      if !is_first then
        is_first := false
      else
        Buffer.add_char ob ',';
        Buffer.add_string ob "\"body\":";
      (
        Yojson.Safe.write_string
      )
        ob x;
    );
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"revision\":";
    (
      write_revision_no
    )
      ob x.revision;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"threads\":";
    (
      write__thread_no_list
    )
      ob x.threads;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"submitted_at\":";
    (
      write_time
    )
      ob x.submitted_at;
    Buffer.add_char ob '}';
)
let string_of_batch ?(len = 1024) x =
  let ob = Buffer.create len in
  write_batch ob x;
  Buffer.contents ob
let read_batch = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_n = ref (None) in
    let field_author = ref (None) in
    let field_verdict = ref (None) in
    let field_body = ref (None) in
    let field_revision = ref (None) in
    let field_threads = ref (None) in
    let field_submitted_at = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 1 -> (
                if String.unsafe_get s pos = 'n' then (
                  0
                )
                else (
                  -1
                )
              )
            | 4 -> (
                if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                  3
                )
                else (
                  -1
                )
              )
            | 6 -> (
                if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                  1
                )
                else (
                  -1
                )
              )
            | 7 -> (
                match String.unsafe_get s pos with
                  | 't' -> (
                      if String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' && String.unsafe_get s (pos+6) = 's' then (
                        5
                      )
                      else (
                        -1
                      )
                    )
                  | 'v' -> (
                      if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'd' && String.unsafe_get s (pos+4) = 'i' && String.unsafe_get s (pos+5) = 'c' && String.unsafe_get s (pos+6) = 't' then (
                        2
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 8 -> (
                if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                  4
                )
                else (
                  -1
                )
              )
            | 12 -> (
                if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'b' && String.unsafe_get s (pos+3) = 'm' && String.unsafe_get s (pos+4) = 'i' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 'a' && String.unsafe_get s (pos+11) = 't' then (
                  6
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_n := (
              Some (
                (
                  read_batch_no
                ) p lb
              )
            );
          | 1 ->
            field_author := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | 2 ->
            field_verdict := (
              Some (
                (
                  read_verdict
                ) p lb
              )
            );
          | 3 ->
            if not (Yojson.Safe.read_null_if_possible p lb) then (
              field_body := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            )
          | 4 ->
            field_revision := (
              Some (
                (
                  read_revision_no
                ) p lb
              )
            );
          | 5 ->
            field_threads := (
              Some (
                (
                  read__thread_no_list
                ) p lb
              )
            );
          | 6 ->
            field_submitted_at := (
              Some (
                (
                  read_time
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 1 -> (
                  if String.unsafe_get s pos = 'n' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                    3
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | 7 -> (
                  match String.unsafe_get s pos with
                    | 't' -> (
                        if String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' && String.unsafe_get s (pos+6) = 's' then (
                          5
                        )
                        else (
                          -1
                        )
                      )
                    | 'v' -> (
                        if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'd' && String.unsafe_get s (pos+4) = 'i' && String.unsafe_get s (pos+5) = 'c' && String.unsafe_get s (pos+6) = 't' then (
                          2
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 8 -> (
                  if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                    4
                  )
                  else (
                    -1
                  )
                )
              | 12 -> (
                  if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'b' && String.unsafe_get s (pos+3) = 'm' && String.unsafe_get s (pos+4) = 'i' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 'a' && String.unsafe_get s (pos+11) = 't' then (
                    6
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_n := (
                Some (
                  (
                    read_batch_no
                  ) p lb
                )
              );
            | 1 ->
              field_author := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | 2 ->
              field_verdict := (
                Some (
                  (
                    read_verdict
                  ) p lb
                )
              );
            | 3 ->
              if not (Yojson.Safe.read_null_if_possible p lb) then (
                field_body := (
                  Some (
                    (
                      Atdgen_runtime.Oj_run.read_string
                    ) p lb
                  )
                );
              )
            | 4 ->
              field_revision := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            | 5 ->
              field_threads := (
                Some (
                  (
                    read__thread_no_list
                  ) p lb
                )
              );
            | 6 ->
              field_submitted_at := (
                Some (
                  (
                    read_time
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            n = (match !field_n with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "n");
            author = (match !field_author with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "author");
            verdict = (match !field_verdict with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "verdict");
            body = !field_body;
            revision = (match !field_revision with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "revision");
            threads = (match !field_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "threads");
            submitted_at = (match !field_submitted_at with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "submitted_at");
          }
         : batch)
      )
)
let batch_of_string s =
  read_batch (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__conflicting_change_list = (
  Atdgen_runtime.Oj_run.write_list (
    write_conflicting_change
  )
)
let string_of__conflicting_change_list ?(len = 1024) x =
  let ob = Buffer.create len in
  write__conflicting_change_list ob x;
  Buffer.contents ob
let read__conflicting_change_list = (
  Atdgen_runtime.Oj_run.read_list (
    read_conflicting_change
  )
)
let _conflicting_change_list_of_string s =
  read__conflicting_change_list (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_submitted : _ -> submitted -> _ = (
  fun ob (x : submitted) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"batch\":";
    (
      write_batch
    )
      ob x.batch;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"conflicts\":";
    (
      write__conflicting_change_list
    )
      ob x.conflicts;
    Buffer.add_char ob '}';
)
let string_of_submitted ?(len = 1024) x =
  let ob = Buffer.create len in
  write_submitted ob x;
  Buffer.contents ob
let read_submitted = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_batch = ref (None) in
    let field_conflicts = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 5 -> (
                if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'c' && String.unsafe_get s (pos+4) = 'h' then (
                  0
                )
                else (
                  -1
                )
              )
            | 9 -> (
                if String.unsafe_get s pos = 'c' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'n' && String.unsafe_get s (pos+3) = 'f' && String.unsafe_get s (pos+4) = 'l' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'c' && String.unsafe_get s (pos+7) = 't' && String.unsafe_get s (pos+8) = 's' then (
                  1
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_batch := (
              Some (
                (
                  read_batch
                ) p lb
              )
            );
          | 1 ->
            field_conflicts := (
              Some (
                (
                  read__conflicting_change_list
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 5 -> (
                  if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'c' && String.unsafe_get s (pos+4) = 'h' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 9 -> (
                  if String.unsafe_get s pos = 'c' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'n' && String.unsafe_get s (pos+3) = 'f' && String.unsafe_get s (pos+4) = 'l' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'c' && String.unsafe_get s (pos+7) = 't' && String.unsafe_get s (pos+8) = 's' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_batch := (
                Some (
                  (
                    read_batch
                  ) p lb
                )
              );
            | 1 ->
              field_conflicts := (
                Some (
                  (
                    read__conflicting_change_list
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            batch = (match !field_batch with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "batch");
            conflicts = (match !field_conflicts with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "conflicts");
          }
         : submitted)
      )
)
let submitted_of_string s =
  read_submitted (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_state_change : _ -> state_change -> _ = (
  fun ob (x : state_change) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"thread\":";
    (
      write_thread_no
    )
      ob x.thread;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"state\":";
    (
      write_thread_state
    )
      ob x.state;
    (match x.body with None -> () | Some x ->
      if !is_first then
        is_first := false
      else
        Buffer.add_char ob ',';
        Buffer.add_string ob "\"body\":";
      (
        Yojson.Safe.write_string
      )
        ob x;
    );
    Buffer.add_char ob '}';
)
let string_of_state_change ?(len = 1024) x =
  let ob = Buffer.create len in
  write_state_change ob x;
  Buffer.contents ob
let read_state_change = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_thread = ref (None) in
    let field_state = ref (None) in
    let field_body = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 4 -> (
                if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                  2
                )
                else (
                  -1
                )
              )
            | 5 -> (
                if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                  1
                )
                else (
                  -1
                )
              )
            | 6 -> (
                if String.unsafe_get s pos = 't' && String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' then (
                  0
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_thread := (
              Some (
                (
                  read_thread_no
                ) p lb
              )
            );
          | 1 ->
            field_state := (
              Some (
                (
                  read_thread_state
                ) p lb
              )
            );
          | 2 ->
            if not (Yojson.Safe.read_null_if_possible p lb) then (
              field_body := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            )
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 4 -> (
                  if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                    2
                  )
                  else (
                    -1
                  )
                )
              | 5 -> (
                  if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  if String.unsafe_get s pos = 't' && String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_thread := (
                Some (
                  (
                    read_thread_no
                  ) p lb
                )
              );
            | 1 ->
              field_state := (
                Some (
                  (
                    read_thread_state
                  ) p lb
                )
              );
            | 2 ->
              if not (Yojson.Safe.read_null_if_possible p lb) then (
                field_body := (
                  Some (
                    (
                      Atdgen_runtime.Oj_run.read_string
                    ) p lb
                  )
                );
              )
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            thread = (match !field_thread with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "thread");
            state = (match !field_state with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "state");
            body = !field_body;
          }
         : state_change)
      )
)
let state_change_of_string s =
  read_state_change (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__x_9121ad5 = (
  fun ob x -> (
    let x = ( Ids.Oid.unwrap ) x in (
      Yojson.Safe.write_string
    ) ob x)
)
let string_of__x_9121ad5 ?(len = 1024) x =
  let ob = Buffer.create len in
  write__x_9121ad5 ob x;
  Buffer.contents ob
let read__x_9121ad5 = (
  fun p lb ->
    let x = (
      Atdgen_runtime.Oj_run.read_string
    ) p lb in
    ( Ids.Oid.wrap ) x
)
let _x_9121ad5_of_string s =
  read__x_9121ad5 (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_oid = (
  write__x_9121ad5
)
let string_of_oid ?(len = 1024) x =
  let ob = Buffer.create len in
  write_oid ob x;
  Buffer.contents ob
let read_oid = (
  read__x_9121ad5
)
let oid_of_string s =
  read_oid (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_revision : _ -> revision -> _ = (
  fun ob (x : revision) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"n\":";
    (
      write_revision_no
    )
      ob x.n;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"base\":";
    (
      write_oid
    )
      ob x.base;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"head\":";
    (
      write_oid
    )
      ob x.head;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"seen_at\":";
    (
      write_time
    )
      ob x.seen_at;
    Buffer.add_char ob '}';
)
let string_of_revision ?(len = 1024) x =
  let ob = Buffer.create len in
  write_revision ob x;
  Buffer.contents ob
let read_revision = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_n = ref (None) in
    let field_base = ref (None) in
    let field_head = ref (None) in
    let field_seen_at = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 1 -> (
                if String.unsafe_get s pos = 'n' then (
                  0
                )
                else (
                  -1
                )
              )
            | 4 -> (
                match String.unsafe_get s pos with
                  | 'b' -> (
                      if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                        1
                      )
                      else (
                        -1
                      )
                    )
                  | 'h' -> (
                      if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'd' then (
                        2
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 7 -> (
                if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 'a' && String.unsafe_get s (pos+6) = 't' then (
                  3
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_n := (
              Some (
                (
                  read_revision_no
                ) p lb
              )
            );
          | 1 ->
            field_base := (
              Some (
                (
                  read_oid
                ) p lb
              )
            );
          | 2 ->
            field_head := (
              Some (
                (
                  read_oid
                ) p lb
              )
            );
          | 3 ->
            field_seen_at := (
              Some (
                (
                  read_time
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 1 -> (
                  if String.unsafe_get s pos = 'n' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  match String.unsafe_get s pos with
                    | 'b' -> (
                        if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                          1
                        )
                        else (
                          -1
                        )
                      )
                    | 'h' -> (
                        if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'd' then (
                          2
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 7 -> (
                  if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 'a' && String.unsafe_get s (pos+6) = 't' then (
                    3
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_n := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            | 1 ->
              field_base := (
                Some (
                  (
                    read_oid
                  ) p lb
                )
              );
            | 2 ->
              field_head := (
                Some (
                  (
                    read_oid
                  ) p lb
                )
              );
            | 3 ->
              field_seen_at := (
                Some (
                  (
                    read_time
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            n = (match !field_n with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "n");
            base = (match !field_base with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "base");
            head = (match !field_head with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "head");
            seen_at = (match !field_seen_at with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "seen_at");
          }
         : revision)
      )
)
let revision_of_string s =
  read_revision (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_revision_event : _ -> revision_event -> _ = (
  fun ob (x : revision_event) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"review\":";
    (
      write_review_id
    )
      ob x.review;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"revision\":";
    (
      write_revision
    )
      ob x.revision;
    Buffer.add_char ob '}';
)
let string_of_revision_event ?(len = 1024) x =
  let ob = Buffer.create len in
  write_revision_event ob x;
  Buffer.contents ob
let read_revision_event = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_review = ref (None) in
    let field_revision = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 6 -> (
                if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                  0
                )
                else (
                  -1
                )
              )
            | 8 -> (
                if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                  1
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_review := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | 1 ->
            field_revision := (
              Some (
                (
                  read_revision
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 6 -> (
                  if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 8 -> (
                  if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_review := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | 1 ->
              field_revision := (
                Some (
                  (
                    read_revision
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            review = (match !field_review with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "review");
            revision = (match !field_revision with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "revision");
          }
         : revision_event)
      )
)
let revision_event_of_string s =
  read_revision_event (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_review_state = (
  fun ob x ->
    match x with
      | `Open -> Buffer.add_string ob "\"open\""
      | `Approved -> Buffer.add_string ob "\"approved\""
      | `Closed -> Buffer.add_string ob "\"closed\""
)
let string_of_review_state ?(len = 1024) x =
  let ob = Buffer.create len in
  write_review_state ob x;
  Buffer.contents ob
let read_review_state = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
      | `Double_quote -> (
          match Yojson.Safe.finish_string p lb with
            | "open" ->
              `Open
            | "approved" ->
              `Approved
            | "closed" ->
              `Closed
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
      | `Square_bracket -> (
          match Atdgen_runtime.Oj_run.read_string p lb with
            | x ->
              Atdgen_runtime.Oj_run.invalid_variant_tag p x
        )
)
let review_state_of_string s =
  read_review_state (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_review_summary : _ -> review_summary -> _ = (
  fun ob (x : review_summary) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"id\":";
    (
      write_review_id
    )
      ob x.id;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"title\":";
    (
      Yojson.Safe.write_string
    )
      ob x.title;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"author\":";
    (
      write_author
    )
      ob x.author;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"branch\":";
    (
      Yojson.Safe.write_string
    )
      ob x.branch;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"base\":";
    (
      Yojson.Safe.write_string
    )
      ob x.base;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"state\":";
    (
      write_review_state
    )
      ob x.state;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"latest_revision\":";
    (
      write_revision_no
    )
      ob x.latest_revision;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"open_threads\":";
    (
      Yojson.Safe.write_int
    )
      ob x.open_threads;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"addressed_threads\":";
    (
      Yojson.Safe.write_int
    )
      ob x.addressed_threads;
    Buffer.add_char ob '}';
)
let string_of_review_summary ?(len = 1024) x =
  let ob = Buffer.create len in
  write_review_summary ob x;
  Buffer.contents ob
let read_review_summary = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_id = ref (None) in
    let field_title = ref (None) in
    let field_author = ref (None) in
    let field_branch = ref (None) in
    let field_base = ref (None) in
    let field_state = ref (None) in
    let field_latest_revision = ref (None) in
    let field_open_threads = ref (None) in
    let field_addressed_threads = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 2 -> (
                if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                  0
                )
                else (
                  -1
                )
              )
            | 4 -> (
                if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                  4
                )
                else (
                  -1
                )
              )
            | 5 -> (
                match String.unsafe_get s pos with
                  | 's' -> (
                      if String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                        5
                      )
                      else (
                        -1
                      )
                    )
                  | 't' -> (
                      if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'l' && String.unsafe_get s (pos+4) = 'e' then (
                        1
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 6 -> (
                match String.unsafe_get s pos with
                  | 'a' -> (
                      if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                        2
                      )
                      else (
                        -1
                      )
                    )
                  | 'b' -> (
                      if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'c' && String.unsafe_get s (pos+5) = 'h' then (
                        3
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 12 -> (
                if String.unsafe_get s pos = 'o' && String.unsafe_get s (pos+1) = 'p' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 'h' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'a' && String.unsafe_get s (pos+10) = 'd' && String.unsafe_get s (pos+11) = 's' then (
                  7
                )
                else (
                  -1
                )
              )
            | 15 -> (
                if String.unsafe_get s pos = 'l' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = '_' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'v' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 's' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 'o' && String.unsafe_get s (pos+14) = 'n' then (
                  6
                )
                else (
                  -1
                )
              )
            | 17 -> (
                if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 't' && String.unsafe_get s (pos+11) = 'h' && String.unsafe_get s (pos+12) = 'r' && String.unsafe_get s (pos+13) = 'e' && String.unsafe_get s (pos+14) = 'a' && String.unsafe_get s (pos+15) = 'd' && String.unsafe_get s (pos+16) = 's' then (
                  8
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_id := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | 1 ->
            field_title := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 2 ->
            field_author := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | 3 ->
            field_branch := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 4 ->
            field_base := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 5 ->
            field_state := (
              Some (
                (
                  read_review_state
                ) p lb
              )
            );
          | 6 ->
            field_latest_revision := (
              Some (
                (
                  read_revision_no
                ) p lb
              )
            );
          | 7 ->
            field_open_threads := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 8 ->
            field_addressed_threads := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 2 -> (
                  if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                    4
                  )
                  else (
                    -1
                  )
                )
              | 5 -> (
                  match String.unsafe_get s pos with
                    | 's' -> (
                        if String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                          5
                        )
                        else (
                          -1
                        )
                      )
                    | 't' -> (
                        if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'l' && String.unsafe_get s (pos+4) = 'e' then (
                          1
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 6 -> (
                  match String.unsafe_get s pos with
                    | 'a' -> (
                        if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                          2
                        )
                        else (
                          -1
                        )
                      )
                    | 'b' -> (
                        if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'c' && String.unsafe_get s (pos+5) = 'h' then (
                          3
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 12 -> (
                  if String.unsafe_get s pos = 'o' && String.unsafe_get s (pos+1) = 'p' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 'h' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'a' && String.unsafe_get s (pos+10) = 'd' && String.unsafe_get s (pos+11) = 's' then (
                    7
                  )
                  else (
                    -1
                  )
                )
              | 15 -> (
                  if String.unsafe_get s pos = 'l' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = '_' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'v' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 's' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 'o' && String.unsafe_get s (pos+14) = 'n' then (
                    6
                  )
                  else (
                    -1
                  )
                )
              | 17 -> (
                  if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 't' && String.unsafe_get s (pos+11) = 'h' && String.unsafe_get s (pos+12) = 'r' && String.unsafe_get s (pos+13) = 'e' && String.unsafe_get s (pos+14) = 'a' && String.unsafe_get s (pos+15) = 'd' && String.unsafe_get s (pos+16) = 's' then (
                    8
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_id := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | 1 ->
              field_title := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 2 ->
              field_author := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | 3 ->
              field_branch := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 4 ->
              field_base := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 5 ->
              field_state := (
                Some (
                  (
                    read_review_state
                  ) p lb
                )
              );
            | 6 ->
              field_latest_revision := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            | 7 ->
              field_open_threads := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 8 ->
              field_addressed_threads := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            id = (match !field_id with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "id");
            title = (match !field_title with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "title");
            author = (match !field_author with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "author");
            branch = (match !field_branch with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "branch");
            base = (match !field_base with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "base");
            state = (match !field_state with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "state");
            latest_revision = (match !field_latest_revision with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "latest_revision");
            open_threads = (match !field_open_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "open_threads");
            addressed_threads = (match !field_addressed_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "addressed_threads");
          }
         : review_summary)
      )
)
let review_summary_of_string s =
  read_review_summary (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__thread_list = (
  Atdgen_runtime.Oj_run.write_list (
    write_thread
  )
)
let string_of__thread_list ?(len = 1024) x =
  let ob = Buffer.create len in
  write__thread_list ob x;
  Buffer.contents ob
let read__thread_list = (
  Atdgen_runtime.Oj_run.read_list (
    read_thread
  )
)
let _thread_list_of_string s =
  read__thread_list (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__revision_list = (
  Atdgen_runtime.Oj_run.write_list (
    write_revision
  )
)
let string_of__revision_list ?(len = 1024) x =
  let ob = Buffer.create len in
  write__revision_list ob x;
  Buffer.contents ob
let read__revision_list = (
  Atdgen_runtime.Oj_run.read_list (
    read_revision
  )
)
let _revision_list_of_string s =
  read__revision_list (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__batch_list = (
  Atdgen_runtime.Oj_run.write_list (
    write_batch
  )
)
let string_of__batch_list ?(len = 1024) x =
  let ob = Buffer.create len in
  write__batch_list ob x;
  Buffer.contents ob
let read__batch_list = (
  Atdgen_runtime.Oj_run.read_list (
    read_batch
  )
)
let _batch_list_of_string s =
  read__batch_list (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_review_detail : _ -> review_detail -> _ = (
  fun ob (x : review_detail) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"id\":";
    (
      write_review_id
    )
      ob x.id;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"title\":";
    (
      Yojson.Safe.write_string
    )
      ob x.title;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"author\":";
    (
      write_author
    )
      ob x.author;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"branch\":";
    (
      Yojson.Safe.write_string
    )
      ob x.branch;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"base\":";
    (
      Yojson.Safe.write_string
    )
      ob x.base;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"state\":";
    (
      write_review_state
    )
      ob x.state;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"latest_revision\":";
    (
      write_revision_no
    )
      ob x.latest_revision;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"open_threads\":";
    (
      Yojson.Safe.write_int
    )
      ob x.open_threads;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"addressed_threads\":";
    (
      Yojson.Safe.write_int
    )
      ob x.addressed_threads;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"body\":";
    (
      Yojson.Safe.write_string
    )
      ob x.body;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"revisions\":";
    (
      write__revision_list
    )
      ob x.revisions;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"batches\":";
    (
      write__batch_list
    )
      ob x.batches;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"threads\":";
    (
      write__thread_list
    )
      ob x.threads;
    Buffer.add_char ob '}';
)
let string_of_review_detail ?(len = 1024) x =
  let ob = Buffer.create len in
  write_review_detail ob x;
  Buffer.contents ob
let read_review_detail = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_id = ref (None) in
    let field_title = ref (None) in
    let field_author = ref (None) in
    let field_branch = ref (None) in
    let field_base = ref (None) in
    let field_state = ref (None) in
    let field_latest_revision = ref (None) in
    let field_open_threads = ref (None) in
    let field_addressed_threads = ref (None) in
    let field_body = ref (None) in
    let field_revisions = ref (None) in
    let field_batches = ref (None) in
    let field_threads = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 2 -> (
                if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                  0
                )
                else (
                  -1
                )
              )
            | 4 -> (
                if String.unsafe_get s pos = 'b' then (
                  match String.unsafe_get s (pos+1) with
                    | 'a' -> (
                        if String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                          4
                        )
                        else (
                          -1
                        )
                      )
                    | 'o' -> (
                        if String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                          9
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
                else (
                  -1
                )
              )
            | 5 -> (
                match String.unsafe_get s pos with
                  | 's' -> (
                      if String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                        5
                      )
                      else (
                        -1
                      )
                    )
                  | 't' -> (
                      if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'l' && String.unsafe_get s (pos+4) = 'e' then (
                        1
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 6 -> (
                match String.unsafe_get s pos with
                  | 'a' -> (
                      if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                        2
                      )
                      else (
                        -1
                      )
                    )
                  | 'b' -> (
                      if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'c' && String.unsafe_get s (pos+5) = 'h' then (
                        3
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 7 -> (
                match String.unsafe_get s pos with
                  | 'b' -> (
                      if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'c' && String.unsafe_get s (pos+4) = 'h' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 's' then (
                        11
                      )
                      else (
                        -1
                      )
                    )
                  | 't' -> (
                      if String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' && String.unsafe_get s (pos+6) = 's' then (
                        12
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 9 -> (
                if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' && String.unsafe_get s (pos+8) = 's' then (
                  10
                )
                else (
                  -1
                )
              )
            | 12 -> (
                if String.unsafe_get s pos = 'o' && String.unsafe_get s (pos+1) = 'p' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 'h' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'a' && String.unsafe_get s (pos+10) = 'd' && String.unsafe_get s (pos+11) = 's' then (
                  7
                )
                else (
                  -1
                )
              )
            | 15 -> (
                if String.unsafe_get s pos = 'l' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = '_' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'v' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 's' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 'o' && String.unsafe_get s (pos+14) = 'n' then (
                  6
                )
                else (
                  -1
                )
              )
            | 17 -> (
                if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 't' && String.unsafe_get s (pos+11) = 'h' && String.unsafe_get s (pos+12) = 'r' && String.unsafe_get s (pos+13) = 'e' && String.unsafe_get s (pos+14) = 'a' && String.unsafe_get s (pos+15) = 'd' && String.unsafe_get s (pos+16) = 's' then (
                  8
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_id := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | 1 ->
            field_title := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 2 ->
            field_author := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | 3 ->
            field_branch := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 4 ->
            field_base := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 5 ->
            field_state := (
              Some (
                (
                  read_review_state
                ) p lb
              )
            );
          | 6 ->
            field_latest_revision := (
              Some (
                (
                  read_revision_no
                ) p lb
              )
            );
          | 7 ->
            field_open_threads := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 8 ->
            field_addressed_threads := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 9 ->
            field_body := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 10 ->
            field_revisions := (
              Some (
                (
                  read__revision_list
                ) p lb
              )
            );
          | 11 ->
            field_batches := (
              Some (
                (
                  read__batch_list
                ) p lb
              )
            );
          | 12 ->
            field_threads := (
              Some (
                (
                  read__thread_list
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 2 -> (
                  if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  if String.unsafe_get s pos = 'b' then (
                    match String.unsafe_get s (pos+1) with
                      | 'a' -> (
                          if String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                            4
                          )
                          else (
                            -1
                          )
                        )
                      | 'o' -> (
                          if String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                            9
                          )
                          else (
                            -1
                          )
                        )
                      | _ -> (
                          -1
                        )
                  )
                  else (
                    -1
                  )
                )
              | 5 -> (
                  match String.unsafe_get s pos with
                    | 's' -> (
                        if String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                          5
                        )
                        else (
                          -1
                        )
                      )
                    | 't' -> (
                        if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'l' && String.unsafe_get s (pos+4) = 'e' then (
                          1
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 6 -> (
                  match String.unsafe_get s pos with
                    | 'a' -> (
                        if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                          2
                        )
                        else (
                          -1
                        )
                      )
                    | 'b' -> (
                        if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'c' && String.unsafe_get s (pos+5) = 'h' then (
                          3
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 7 -> (
                  match String.unsafe_get s pos with
                    | 'b' -> (
                        if String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'c' && String.unsafe_get s (pos+4) = 'h' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 's' then (
                          11
                        )
                        else (
                          -1
                        )
                      )
                    | 't' -> (
                        if String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' && String.unsafe_get s (pos+6) = 's' then (
                          12
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 9 -> (
                  if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' && String.unsafe_get s (pos+8) = 's' then (
                    10
                  )
                  else (
                    -1
                  )
                )
              | 12 -> (
                  if String.unsafe_get s pos = 'o' && String.unsafe_get s (pos+1) = 'p' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 'h' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'a' && String.unsafe_get s (pos+10) = 'd' && String.unsafe_get s (pos+11) = 's' then (
                    7
                  )
                  else (
                    -1
                  )
                )
              | 15 -> (
                  if String.unsafe_get s pos = 'l' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = '_' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'v' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 's' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 'o' && String.unsafe_get s (pos+14) = 'n' then (
                    6
                  )
                  else (
                    -1
                  )
                )
              | 17 -> (
                  if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 't' && String.unsafe_get s (pos+11) = 'h' && String.unsafe_get s (pos+12) = 'r' && String.unsafe_get s (pos+13) = 'e' && String.unsafe_get s (pos+14) = 'a' && String.unsafe_get s (pos+15) = 'd' && String.unsafe_get s (pos+16) = 's' then (
                    8
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_id := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | 1 ->
              field_title := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 2 ->
              field_author := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | 3 ->
              field_branch := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 4 ->
              field_base := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 5 ->
              field_state := (
                Some (
                  (
                    read_review_state
                  ) p lb
                )
              );
            | 6 ->
              field_latest_revision := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            | 7 ->
              field_open_threads := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 8 ->
              field_addressed_threads := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 9 ->
              field_body := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 10 ->
              field_revisions := (
                Some (
                  (
                    read__revision_list
                  ) p lb
                )
              );
            | 11 ->
              field_batches := (
                Some (
                  (
                    read__batch_list
                  ) p lb
                )
              );
            | 12 ->
              field_threads := (
                Some (
                  (
                    read__thread_list
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            id = (match !field_id with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "id");
            title = (match !field_title with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "title");
            author = (match !field_author with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "author");
            branch = (match !field_branch with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "branch");
            base = (match !field_base with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "base");
            state = (match !field_state with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "state");
            latest_revision = (match !field_latest_revision with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "latest_revision");
            open_threads = (match !field_open_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "open_threads");
            addressed_threads = (match !field_addressed_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "addressed_threads");
            body = (match !field_body with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "body");
            revisions = (match !field_revisions with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "revisions");
            batches = (match !field_batches with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "batches");
            threads = (match !field_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "threads");
          }
         : review_detail)
      )
)
let review_detail_of_string s =
  read_review_detail (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_review : _ -> review -> _ = (
  fun ob (x : review) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"id\":";
    (
      write_review_id
    )
      ob x.id;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"title\":";
    (
      Yojson.Safe.write_string
    )
      ob x.title;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"author\":";
    (
      write_author
    )
      ob x.author;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"branch\":";
    (
      Yojson.Safe.write_string
    )
      ob x.branch;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"base\":";
    (
      Yojson.Safe.write_string
    )
      ob x.base;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"state\":";
    (
      write_review_state
    )
      ob x.state;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"latest_revision\":";
    (
      write_revision_no
    )
      ob x.latest_revision;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"open_threads\":";
    (
      Yojson.Safe.write_int
    )
      ob x.open_threads;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"addressed_threads\":";
    (
      Yojson.Safe.write_int
    )
      ob x.addressed_threads;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"body\":";
    (
      Yojson.Safe.write_string
    )
      ob x.body;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"revisions\":";
    (
      write__revision_list
    )
      ob x.revisions;
    Buffer.add_char ob '}';
)
let string_of_review ?(len = 1024) x =
  let ob = Buffer.create len in
  write_review ob x;
  Buffer.contents ob
let read_review = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_id = ref (None) in
    let field_title = ref (None) in
    let field_author = ref (None) in
    let field_branch = ref (None) in
    let field_base = ref (None) in
    let field_state = ref (None) in
    let field_latest_revision = ref (None) in
    let field_open_threads = ref (None) in
    let field_addressed_threads = ref (None) in
    let field_body = ref (None) in
    let field_revisions = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 2 -> (
                if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                  0
                )
                else (
                  -1
                )
              )
            | 4 -> (
                if String.unsafe_get s pos = 'b' then (
                  match String.unsafe_get s (pos+1) with
                    | 'a' -> (
                        if String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                          4
                        )
                        else (
                          -1
                        )
                      )
                    | 'o' -> (
                        if String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                          9
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
                else (
                  -1
                )
              )
            | 5 -> (
                match String.unsafe_get s pos with
                  | 's' -> (
                      if String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                        5
                      )
                      else (
                        -1
                      )
                    )
                  | 't' -> (
                      if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'l' && String.unsafe_get s (pos+4) = 'e' then (
                        1
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 6 -> (
                match String.unsafe_get s pos with
                  | 'a' -> (
                      if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                        2
                      )
                      else (
                        -1
                      )
                    )
                  | 'b' -> (
                      if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'c' && String.unsafe_get s (pos+5) = 'h' then (
                        3
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 9 -> (
                if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' && String.unsafe_get s (pos+8) = 's' then (
                  10
                )
                else (
                  -1
                )
              )
            | 12 -> (
                if String.unsafe_get s pos = 'o' && String.unsafe_get s (pos+1) = 'p' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 'h' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'a' && String.unsafe_get s (pos+10) = 'd' && String.unsafe_get s (pos+11) = 's' then (
                  7
                )
                else (
                  -1
                )
              )
            | 15 -> (
                if String.unsafe_get s pos = 'l' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = '_' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'v' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 's' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 'o' && String.unsafe_get s (pos+14) = 'n' then (
                  6
                )
                else (
                  -1
                )
              )
            | 17 -> (
                if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 't' && String.unsafe_get s (pos+11) = 'h' && String.unsafe_get s (pos+12) = 'r' && String.unsafe_get s (pos+13) = 'e' && String.unsafe_get s (pos+14) = 'a' && String.unsafe_get s (pos+15) = 'd' && String.unsafe_get s (pos+16) = 's' then (
                  8
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_id := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | 1 ->
            field_title := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 2 ->
            field_author := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | 3 ->
            field_branch := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 4 ->
            field_base := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 5 ->
            field_state := (
              Some (
                (
                  read_review_state
                ) p lb
              )
            );
          | 6 ->
            field_latest_revision := (
              Some (
                (
                  read_revision_no
                ) p lb
              )
            );
          | 7 ->
            field_open_threads := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 8 ->
            field_addressed_threads := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_int
                ) p lb
              )
            );
          | 9 ->
            field_body := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 10 ->
            field_revisions := (
              Some (
                (
                  read__revision_list
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 2 -> (
                  if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 4 -> (
                  if String.unsafe_get s pos = 'b' then (
                    match String.unsafe_get s (pos+1) with
                      | 'a' -> (
                          if String.unsafe_get s (pos+2) = 's' && String.unsafe_get s (pos+3) = 'e' then (
                            4
                          )
                          else (
                            -1
                          )
                        )
                      | 'o' -> (
                          if String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                            9
                          )
                          else (
                            -1
                          )
                        )
                      | _ -> (
                          -1
                        )
                  )
                  else (
                    -1
                  )
                )
              | 5 -> (
                  match String.unsafe_get s pos with
                    | 's' -> (
                        if String.unsafe_get s (pos+1) = 't' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 't' && String.unsafe_get s (pos+4) = 'e' then (
                          5
                        )
                        else (
                          -1
                        )
                      )
                    | 't' -> (
                        if String.unsafe_get s (pos+1) = 'i' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'l' && String.unsafe_get s (pos+4) = 'e' then (
                          1
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 6 -> (
                  match String.unsafe_get s pos with
                    | 'a' -> (
                        if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                          2
                        )
                        else (
                          -1
                        )
                      )
                    | 'b' -> (
                        if String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = 'c' && String.unsafe_get s (pos+5) = 'h' then (
                          3
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 9 -> (
                  if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' && String.unsafe_get s (pos+8) = 's' then (
                    10
                  )
                  else (
                    -1
                  )
                )
              | 12 -> (
                  if String.unsafe_get s pos = 'o' && String.unsafe_get s (pos+1) = 'p' && String.unsafe_get s (pos+2) = 'e' && String.unsafe_get s (pos+3) = 'n' && String.unsafe_get s (pos+4) = '_' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = 'h' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'a' && String.unsafe_get s (pos+10) = 'd' && String.unsafe_get s (pos+11) = 's' then (
                    7
                  )
                  else (
                    -1
                  )
                )
              | 15 -> (
                  if String.unsafe_get s pos = 'l' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 't' && String.unsafe_get s (pos+6) = '_' && String.unsafe_get s (pos+7) = 'r' && String.unsafe_get s (pos+8) = 'e' && String.unsafe_get s (pos+9) = 'v' && String.unsafe_get s (pos+10) = 'i' && String.unsafe_get s (pos+11) = 's' && String.unsafe_get s (pos+12) = 'i' && String.unsafe_get s (pos+13) = 'o' && String.unsafe_get s (pos+14) = 'n' then (
                    6
                  )
                  else (
                    -1
                  )
                )
              | 17 -> (
                  if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'd' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 's' && String.unsafe_get s (pos+7) = 'e' && String.unsafe_get s (pos+8) = 'd' && String.unsafe_get s (pos+9) = '_' && String.unsafe_get s (pos+10) = 't' && String.unsafe_get s (pos+11) = 'h' && String.unsafe_get s (pos+12) = 'r' && String.unsafe_get s (pos+13) = 'e' && String.unsafe_get s (pos+14) = 'a' && String.unsafe_get s (pos+15) = 'd' && String.unsafe_get s (pos+16) = 's' then (
                    8
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_id := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | 1 ->
              field_title := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 2 ->
              field_author := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | 3 ->
              field_branch := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 4 ->
              field_base := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 5 ->
              field_state := (
                Some (
                  (
                    read_review_state
                  ) p lb
                )
              );
            | 6 ->
              field_latest_revision := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            | 7 ->
              field_open_threads := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 8 ->
              field_addressed_threads := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_int
                  ) p lb
                )
              );
            | 9 ->
              field_body := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 10 ->
              field_revisions := (
                Some (
                  (
                    read__revision_list
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            id = (match !field_id with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "id");
            title = (match !field_title with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "title");
            author = (match !field_author with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "author");
            branch = (match !field_branch with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "branch");
            base = (match !field_base with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "base");
            state = (match !field_state with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "state");
            latest_revision = (match !field_latest_revision with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "latest_revision");
            open_threads = (match !field_open_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "open_threads");
            addressed_threads = (match !field_addressed_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "addressed_threads");
            body = (match !field_body with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "body");
            revisions = (match !field_revisions with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "revisions");
          }
         : review)
      )
)
let review_of_string s =
  read_review (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_reply : _ -> reply -> _ = (
  fun ob (x : reply) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"thread\":";
    (
      write_thread_no
    )
      ob x.thread;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"body\":";
    (
      Yojson.Safe.write_string
    )
      ob x.body;
    (match x.suggestion with None -> () | Some x ->
      if !is_first then
        is_first := false
      else
        Buffer.add_char ob ',';
        Buffer.add_string ob "\"suggestion\":";
      (
        Yojson.Safe.write_string
      )
        ob x;
    );
    Buffer.add_char ob '}';
)
let string_of_reply ?(len = 1024) x =
  let ob = Buffer.create len in
  write_reply ob x;
  Buffer.contents ob
let read_reply = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_thread = ref (None) in
    let field_body = ref (None) in
    let field_suggestion = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 4 -> (
                if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                  1
                )
                else (
                  -1
                )
              )
            | 6 -> (
                if String.unsafe_get s pos = 't' && String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' then (
                  0
                )
                else (
                  -1
                )
              )
            | 10 -> (
                if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'g' && String.unsafe_get s (pos+3) = 'g' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'i' && String.unsafe_get s (pos+8) = 'o' && String.unsafe_get s (pos+9) = 'n' then (
                  2
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_thread := (
              Some (
                (
                  read_thread_no
                ) p lb
              )
            );
          | 1 ->
            field_body := (
              Some (
                (
                  Atdgen_runtime.Oj_run.read_string
                ) p lb
              )
            );
          | 2 ->
            if not (Yojson.Safe.read_null_if_possible p lb) then (
              field_suggestion := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            )
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 4 -> (
                  if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'o' && String.unsafe_get s (pos+2) = 'd' && String.unsafe_get s (pos+3) = 'y' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  if String.unsafe_get s pos = 't' && String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 10 -> (
                  if String.unsafe_get s pos = 's' && String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 'g' && String.unsafe_get s (pos+3) = 'g' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 's' && String.unsafe_get s (pos+6) = 't' && String.unsafe_get s (pos+7) = 'i' && String.unsafe_get s (pos+8) = 'o' && String.unsafe_get s (pos+9) = 'n' then (
                    2
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_thread := (
                Some (
                  (
                    read_thread_no
                  ) p lb
                )
              );
            | 1 ->
              field_body := (
                Some (
                  (
                    Atdgen_runtime.Oj_run.read_string
                  ) p lb
                )
              );
            | 2 ->
              if not (Yojson.Safe.read_null_if_possible p lb) then (
                field_suggestion := (
                  Some (
                    (
                      Atdgen_runtime.Oj_run.read_string
                    ) p lb
                  )
                );
              )
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            thread = (match !field_thread with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "thread");
            body = (match !field_body with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "body");
            suggestion = !field_suggestion;
          }
         : reply)
      )
)
let reply_of_string s =
  read_reply (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_closed_event : _ -> closed_event -> _ = (
  fun ob (x : closed_event) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"review\":";
    (
      write_review_id
    )
      ob x.review;
    Buffer.add_char ob '}';
)
let string_of_closed_event ?(len = 1024) x =
  let ob = Buffer.create len in
  write_closed_event ob x;
  Buffer.contents ob
let read_closed_event = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_review = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          if len = 6 && String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
            0
          )
          else (
            -1
          )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_review := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            if len = 6 && String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
              0
            )
            else (
              -1
            )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_review := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            review = (match !field_review with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "review");
          }
         : closed_event)
      )
)
let closed_event_of_string s =
  read_closed_event (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_batch_event : _ -> batch_event -> _ = (
  fun ob (x : batch_event) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"review\":";
    (
      write_review_id
    )
      ob x.review;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"batch\":";
    (
      write_batch
    )
      ob x.batch;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"threads\":";
    (
      write__thread_list
    )
      ob x.threads;
    Buffer.add_char ob '}';
)
let string_of_batch_event ?(len = 1024) x =
  let ob = Buffer.create len in
  write_batch_event ob x;
  Buffer.contents ob
let read_batch_event = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_review = ref (None) in
    let field_batch = ref (None) in
    let field_threads = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 5 -> (
                if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'c' && String.unsafe_get s (pos+4) = 'h' then (
                  1
                )
                else (
                  -1
                )
              )
            | 6 -> (
                if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                  0
                )
                else (
                  -1
                )
              )
            | 7 -> (
                if String.unsafe_get s pos = 't' && String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' && String.unsafe_get s (pos+6) = 's' then (
                  2
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_review := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | 1 ->
            field_batch := (
              Some (
                (
                  read_batch
                ) p lb
              )
            );
          | 2 ->
            field_threads := (
              Some (
                (
                  read__thread_list
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 5 -> (
                  if String.unsafe_get s pos = 'b' && String.unsafe_get s (pos+1) = 'a' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'c' && String.unsafe_get s (pos+4) = 'h' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 7 -> (
                  if String.unsafe_get s pos = 't' && String.unsafe_get s (pos+1) = 'h' && String.unsafe_get s (pos+2) = 'r' && String.unsafe_get s (pos+3) = 'e' && String.unsafe_get s (pos+4) = 'a' && String.unsafe_get s (pos+5) = 'd' && String.unsafe_get s (pos+6) = 's' then (
                    2
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_review := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | 1 ->
              field_batch := (
                Some (
                  (
                    read_batch
                  ) p lb
                )
              );
            | 2 ->
              field_threads := (
                Some (
                  (
                    read__thread_list
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            review = (match !field_review with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "review");
            batch = (match !field_batch with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "batch");
            threads = (match !field_threads with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "threads");
          }
         : batch_event)
      )
)
let batch_event_of_string s =
  read_batch_event (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_event = (
  Atdgen_runtime.Oj_run.write_with_adapter Kind_field.restore (
    fun ob x ->
      match x with
        | `Revision x ->
          Buffer.add_string ob "[\"revision\",";
          (
            write_revision_event
          ) ob x;
          Buffer.add_char ob ']'
        | `Batch x ->
          Buffer.add_string ob "[\"batch\",";
          (
            write_batch_event
          ) ob x;
          Buffer.add_char ob ']'
        | `Closed x ->
          Buffer.add_string ob "[\"closed\",";
          (
            write_closed_event
          ) ob x;
          Buffer.add_char ob ']'
  )
)
let string_of_event ?(len = 1024) x =
  let ob = Buffer.create len in
  write_event ob x;
  Buffer.contents ob
let read_event = (
  Atdgen_runtime.Oj_run.read_with_adapter Kind_field.normalize (
    fun p lb ->
      Yojson.Safe.read_space p lb;
      match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
        | `Double_quote -> (
            match Yojson.Safe.finish_string p lb with
              | x ->
                Atdgen_runtime.Oj_run.invalid_variant_tag p x
          )
        | `Square_bracket -> (
            match Atdgen_runtime.Oj_run.read_string p lb with
              | "revision" ->
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_comma p lb;
                Yojson.Safe.read_space p lb;
                let x = (
                    read_revision_event
                  ) p lb
                in
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_rbr p lb;
                `Revision x
              | "batch" ->
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_comma p lb;
                Yojson.Safe.read_space p lb;
                let x = (
                    read_batch_event
                  ) p lb
                in
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_rbr p lb;
                `Batch x
              | "closed" ->
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_comma p lb;
                Yojson.Safe.read_space p lb;
                let x = (
                    read_closed_event
                  ) p lb
                in
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_rbr p lb;
                `Closed x
              | x ->
                Atdgen_runtime.Oj_run.invalid_variant_tag p x
          )
  )
)
let event_of_string s =
  read_event (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_draft_action = (
  Atdgen_runtime.Oj_run.write_with_adapter Kind_field.restore (
    fun ob x ->
      match x with
        | `Start_thread x ->
          Buffer.add_string ob "[\"start_thread\",";
          (
            write_thread_start
          ) ob x;
          Buffer.add_char ob ']'
        | `Reply x ->
          Buffer.add_string ob "[\"reply\",";
          (
            write_reply
          ) ob x;
          Buffer.add_char ob ']'
        | `Set_state x ->
          Buffer.add_string ob "[\"set_state\",";
          (
            write_state_change
          ) ob x;
          Buffer.add_char ob ']'
  )
)
let string_of_draft_action ?(len = 1024) x =
  let ob = Buffer.create len in
  write_draft_action ob x;
  Buffer.contents ob
let read_draft_action = (
  Atdgen_runtime.Oj_run.read_with_adapter Kind_field.normalize (
    fun p lb ->
      Yojson.Safe.read_space p lb;
      match Atdgen_runtime.Yojson_extra.start_any_variant p lb with
        | `Double_quote -> (
            match Yojson.Safe.finish_string p lb with
              | x ->
                Atdgen_runtime.Oj_run.invalid_variant_tag p x
          )
        | `Square_bracket -> (
            match Atdgen_runtime.Oj_run.read_string p lb with
              | "start_thread" ->
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_comma p lb;
                Yojson.Safe.read_space p lb;
                let x = (
                    read_thread_start
                  ) p lb
                in
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_rbr p lb;
                `Start_thread x
              | "reply" ->
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_comma p lb;
                Yojson.Safe.read_space p lb;
                let x = (
                    read_reply
                  ) p lb
                in
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_rbr p lb;
                `Reply x
              | "set_state" ->
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_comma p lb;
                Yojson.Safe.read_space p lb;
                let x = (
                    read_state_change
                  ) p lb
                in
                Yojson.Safe.read_space p lb;
                Yojson.Safe.read_rbr p lb;
                `Set_state x
              | x ->
                Atdgen_runtime.Oj_run.invalid_variant_tag p x
          )
  )
)
let draft_action_of_string s =
  read_draft_action (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_draft_entry : _ -> draft_entry -> _ = (
  fun ob (x : draft_entry) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"id\":";
    (
      write_draft_entry_id
    )
      ob x.id;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"revision\":";
    (
      write_revision_no
    )
      ob x.revision;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"drafted_at\":";
    (
      write_time
    )
      ob x.drafted_at;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"action\":";
    (
      write_draft_action
    )
      ob x.action;
    Buffer.add_char ob '}';
)
let string_of_draft_entry ?(len = 1024) x =
  let ob = Buffer.create len in
  write_draft_entry ob x;
  Buffer.contents ob
let read_draft_entry = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_id = ref (None) in
    let field_revision = ref (None) in
    let field_drafted_at = ref (None) in
    let field_action = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 2 -> (
                if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                  0
                )
                else (
                  -1
                )
              )
            | 6 -> (
                if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'c' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'n' then (
                  3
                )
                else (
                  -1
                )
              )
            | 8 -> (
                if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                  1
                )
                else (
                  -1
                )
              )
            | 10 -> (
                if String.unsafe_get s pos = 'd' && String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'f' && String.unsafe_get s (pos+4) = 't' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 'd' && String.unsafe_get s (pos+7) = '_' && String.unsafe_get s (pos+8) = 'a' && String.unsafe_get s (pos+9) = 't' then (
                  2
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_id := (
              Some (
                (
                  read_draft_entry_id
                ) p lb
              )
            );
          | 1 ->
            field_revision := (
              Some (
                (
                  read_revision_no
                ) p lb
              )
            );
          | 2 ->
            field_drafted_at := (
              Some (
                (
                  read_time
                ) p lb
              )
            );
          | 3 ->
            field_action := (
              Some (
                (
                  read_draft_action
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 2 -> (
                  if String.unsafe_get s pos = 'i' && String.unsafe_get s (pos+1) = 'd' then (
                    0
                  )
                  else (
                    -1
                  )
                )
              | 6 -> (
                  if String.unsafe_get s pos = 'a' && String.unsafe_get s (pos+1) = 'c' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'n' then (
                    3
                  )
                  else (
                    -1
                  )
                )
              | 8 -> (
                  if String.unsafe_get s pos = 'r' && String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 's' && String.unsafe_get s (pos+5) = 'i' && String.unsafe_get s (pos+6) = 'o' && String.unsafe_get s (pos+7) = 'n' then (
                    1
                  )
                  else (
                    -1
                  )
                )
              | 10 -> (
                  if String.unsafe_get s pos = 'd' && String.unsafe_get s (pos+1) = 'r' && String.unsafe_get s (pos+2) = 'a' && String.unsafe_get s (pos+3) = 'f' && String.unsafe_get s (pos+4) = 't' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 'd' && String.unsafe_get s (pos+7) = '_' && String.unsafe_get s (pos+8) = 'a' && String.unsafe_get s (pos+9) = 't' then (
                    2
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_id := (
                Some (
                  (
                    read_draft_entry_id
                  ) p lb
                )
              );
            | 1 ->
              field_revision := (
                Some (
                  (
                    read_revision_no
                  ) p lb
                )
              );
            | 2 ->
              field_drafted_at := (
                Some (
                  (
                    read_time
                  ) p lb
                )
              );
            | 3 ->
              field_action := (
                Some (
                  (
                    read_draft_action
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            id = (match !field_id with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "id");
            revision = (match !field_revision with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "revision");
            drafted_at = (match !field_drafted_at with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "drafted_at");
            action = (match !field_action with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "action");
          }
         : draft_entry)
      )
)
let draft_entry_of_string s =
  read_draft_entry (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write__draft_entry_list = (
  Atdgen_runtime.Oj_run.write_list (
    write_draft_entry
  )
)
let string_of__draft_entry_list ?(len = 1024) x =
  let ob = Buffer.create len in
  write__draft_entry_list ob x;
  Buffer.contents ob
let read__draft_entry_list = (
  Atdgen_runtime.Oj_run.read_list (
    read_draft_entry
  )
)
let _draft_entry_list_of_string s =
  read__draft_entry_list (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
let write_draft : _ -> draft -> _ = (
  fun ob (x : draft) ->
    Buffer.add_char ob '{';
    let is_first = ref true in
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"review\":";
    (
      write_review_id
    )
      ob x.review;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"author\":";
    (
      write_author
    )
      ob x.author;
    if !is_first then
      is_first := false
    else
      Buffer.add_char ob ',';
      Buffer.add_string ob "\"entries\":";
    (
      write__draft_entry_list
    )
      ob x.entries;
    Buffer.add_char ob '}';
)
let string_of_draft ?(len = 1024) x =
  let ob = Buffer.create len in
  write_draft ob x;
  Buffer.contents ob
let read_draft = (
  fun p lb ->
    Yojson.Safe.read_space p lb;
    Yojson.Safe.read_lcurl p lb;
    let field_review = ref (None) in
    let field_author = ref (None) in
    let field_entries = ref (None) in
    try
      Yojson.Safe.read_space p lb;
      Yojson.Safe.read_object_end lb;
      Yojson.Safe.read_space p lb;
      let f =
        fun s pos len ->
          if pos < 0 || len < 0 || pos + len > String.length s then
            invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
          match len with
            | 6 -> (
                match String.unsafe_get s pos with
                  | 'a' -> (
                      if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                        1
                      )
                      else (
                        -1
                      )
                    )
                  | 'r' -> (
                      if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                        0
                      )
                      else (
                        -1
                      )
                    )
                  | _ -> (
                      -1
                    )
              )
            | 7 -> (
                if String.unsafe_get s pos = 'e' && String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'i' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 's' then (
                  2
                )
                else (
                  -1
                )
              )
            | _ -> (
                -1
              )
      in
      let i = Yojson.Safe.map_ident p f lb in
      Atdgen_runtime.Oj_run.read_until_field_value p lb;
      (
        match i with
          | 0 ->
            field_review := (
              Some (
                (
                  read_review_id
                ) p lb
              )
            );
          | 1 ->
            field_author := (
              Some (
                (
                  read_author
                ) p lb
              )
            );
          | 2 ->
            field_entries := (
              Some (
                (
                  read__draft_entry_list
                ) p lb
              )
            );
          | _ -> (
              Yojson.Safe.skip_json p lb
            )
      );
      while true do
        Yojson.Safe.read_space p lb;
        Yojson.Safe.read_object_sep p lb;
        Yojson.Safe.read_space p lb;
        let f =
          fun s pos len ->
            if pos < 0 || len < 0 || pos + len > String.length s then
              invalid_arg (Printf.sprintf "out-of-bounds substring position or length: string = %S, requested position = %i, requested length = %i" s pos len);
            match len with
              | 6 -> (
                  match String.unsafe_get s pos with
                    | 'a' -> (
                        if String.unsafe_get s (pos+1) = 'u' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'h' && String.unsafe_get s (pos+4) = 'o' && String.unsafe_get s (pos+5) = 'r' then (
                          1
                        )
                        else (
                          -1
                        )
                      )
                    | 'r' -> (
                        if String.unsafe_get s (pos+1) = 'e' && String.unsafe_get s (pos+2) = 'v' && String.unsafe_get s (pos+3) = 'i' && String.unsafe_get s (pos+4) = 'e' && String.unsafe_get s (pos+5) = 'w' then (
                          0
                        )
                        else (
                          -1
                        )
                      )
                    | _ -> (
                        -1
                      )
                )
              | 7 -> (
                  if String.unsafe_get s pos = 'e' && String.unsafe_get s (pos+1) = 'n' && String.unsafe_get s (pos+2) = 't' && String.unsafe_get s (pos+3) = 'r' && String.unsafe_get s (pos+4) = 'i' && String.unsafe_get s (pos+5) = 'e' && String.unsafe_get s (pos+6) = 's' then (
                    2
                  )
                  else (
                    -1
                  )
                )
              | _ -> (
                  -1
                )
        in
        let i = Yojson.Safe.map_ident p f lb in
        Atdgen_runtime.Oj_run.read_until_field_value p lb;
        (
          match i with
            | 0 ->
              field_review := (
                Some (
                  (
                    read_review_id
                  ) p lb
                )
              );
            | 1 ->
              field_author := (
                Some (
                  (
                    read_author
                  ) p lb
                )
              );
            | 2 ->
              field_entries := (
                Some (
                  (
                    read__draft_entry_list
                  ) p lb
                )
              );
            | _ -> (
                Yojson.Safe.skip_json p lb
              )
        );
      done;
      assert false;
    with Yojson.End_of_object -> (
        (
          {
            review = (match !field_review with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "review");
            author = (match !field_author with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "author");
            entries = (match !field_entries with Some x -> x | None -> Atdgen_runtime.Oj_run.missing_field p "entries");
          }
         : draft)
      )
)
let draft_of_string s =
  read_draft (Yojson.Safe.init_lexer ()) (Lexing.from_string s)
