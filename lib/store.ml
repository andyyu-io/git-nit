open Types

type t = { db : Db.t; lock : Eio.Mutex.t }
type tx = Db.t

let path ~common_dir = Filename.concat common_dir "git-nit.db"

let open_ file last =
  let db =
    Eio_unix.run_in_systhread (fun () ->
        let db = Db.open_ file in
        let target = List.length Migrations.all in
        match Migrator.run db last ~target Migrations.all with
        | Ok () -> db
        | Error problems ->
            Db.close db;
            Error.fail (Schema_mismatch problems))
  in
  { db; lock = Eio.Mutex.create () }

let in_systhread t f =
  Eio.Mutex.use_ro t.lock (fun () ->
      Eio_unix.run_in_systhread (fun () -> f t.db))

let close t = in_systhread t Db.close
let read t f = in_systhread t (fun db -> Db.deferred db (fun () -> f db))
let write t f = in_systhread t (fun db -> Db.immediate db (fun () -> f db))
let data_version = Db.data_version

type plan = { sql : string; steps : string list }

let query_plans t =
  read t (fun db ->
      List.map
        (fun sql -> { sql = Db.Sql.text sql; steps = Db.query_plan db sql })
        (Db.Sql.all ()))

(* Parameters and columns for the domain types. *)

let enum what of_string s =
  match of_string s with
  | Some x -> x
  | None -> Format.kasprintf failwith "unknown %s in the database: %s" what s

let p_text = Db.Param.text
let p_int = Db.Param.int
let p_time t = Db.Param.text (Time.to_string t)
let p_oid o = Db.Param.text (Oid.to_string o)
let p_author a = [ p_text (Author.to_string a) ]
let p_review id = Db.Param.int (Review_id.to_int id)
let p_thread n = Db.Param.int (Thread_no.to_int n)
let p_revision n = Db.Param.int (Revision_no.to_int n)
let p_batch n = Db.Param.int (Batch_no.to_int n)
let p_seq s = Db.Param.int (Event_seq.to_int s)
let c_time r i = Time.of_string (Db.Col.text r i)
let c_oid r i = Oid.of_string (Db.Col.text r i)
let c_author r i = Author.of_string (Db.Col.text r i)
let c_batch r i = Batch_no.of_int (Db.Col.int r i)
let c_revision r i = Revision_no.of_int (Db.Col.int r i)

let c_review_state r i =
  enum "review state" Review_state.of_string (Db.Col.text r i)

let c_thread_state r i =
  enum "thread state" Thread_state.of_string (Db.Col.text r i)

let c_side r i = enum "side" Side.of_string (Db.Col.text r i)
let c_verdict r i = enum "verdict" Verdict.of_string (Db.Col.text r i)

let next_no db sql (rid : Review_id.t) =
  Db.query_one db sql [ p_review rid ] (fun r -> Db.Col.int r 0)

module Reviews = struct
  type row = {
    id : Review_id.t;
    title : string;
    body : string;
    author : Author.t;
    branch : string;
    base : string;
    state : Review_state.t;
    created_at : Time.t;
  }

  let select =
    "SELECT id, title, body, author, branch, base, state, created_at FROM \
     reviews"

  let of_row r =
    {
      id = Review_id.of_int (Db.Col.int r 0);
      title = Db.Col.text r 1;
      body = Db.Col.text r 2;
      author = c_author r 3;
      branch = Db.Col.text r 4;
      base = Db.Col.text r 5;
      state = c_review_state r 6;
      created_at = c_time r 7;
    }

  let insert_sql =
    Db.Sql.v
      "INSERT INTO reviews (title, body, author, branch, base, state, \
       created_at) VALUES (?, ?, ?, ?, ?, ?, ?)"

  let insert db ~title ~body ~author ~branch ~base ~created_at =
    Db.exec db insert_sql
      ([ p_text title; p_text body ]
      @ p_author author
      @ [
          p_text branch;
          p_text base;
          p_text (Review_state.to_string `Open);
          p_time created_at;
        ]);
    Review_id.of_int (Db.last_insert_rowid db)

  let find_sql = Db.Sql.v (Format.asprintf "%s WHERE id = ?" select)

  let find db (rid : Review_id.t) =
    match Db.query db find_sql [ p_review rid ] of_row with
    | [ r ] -> Some r
    | _ -> None

  let all_sql = Db.Sql.v (Format.asprintf "%s ORDER BY created_at, id" select)

  let in_state_sql =
    Db.Sql.v
      (Format.asprintf "%s WHERE state = ? ORDER BY created_at, id" select)

  let list db = function
    | None -> Db.query db all_sql [] of_row
    | Some s ->
        Db.query db in_state_sql [ p_text (Review_state.to_string s) ] of_row

  (* The condition is written as in [one_live_review_per_branch], so the
     query can use that index. *)
  let live_on_branch_sql =
    Db.Sql.v "SELECT id FROM reviews WHERE branch = ? AND state <> 'closed'"

  let live_on_branch db branch =
    match
      Db.query db live_on_branch_sql
        [ p_text branch ]
        (fun r -> Review_id.of_int (Db.Col.int r 0))
    with
    | [ id ] -> Some id
    | [] -> None
    | _ -> Format.kasprintf failwith "several live reviews on branch %s" branch

  let set_state_sql = Db.Sql.v "UPDATE reviews SET state = ? WHERE id = ?"

  let set_state db (rid : Review_id.t) s =
    Db.exec db set_state_sql [ p_text (Review_state.to_string s); p_review rid ]
end

module Revisions = struct
  let all_sql =
    Db.Sql.v
      "SELECT n, base, head, seen_at FROM revisions WHERE review = ? ORDER BY \
       seen_at, n"

  let all db (rid : Review_id.t) =
    Db.query db all_sql
      [ p_review rid ]
      (fun r : revision ->
        {
          n = c_revision r 0;
          base = c_oid r 1;
          head = c_oid r 2;
          seen_at = c_time r 3;
        })

  let insert_sql =
    Db.Sql.v
      "INSERT INTO revisions (review, n, base, head, seen_at) VALUES (?, ?, ?, \
       ?, ?)"

  let insert db (rid : Review_id.t) (rev : revision) =
    Db.exec db insert_sql
      [
        p_review rid;
        p_revision rev.n;
        p_oid rev.base;
        p_oid rev.head;
        p_time rev.seen_at;
      ]
end

module Threads = struct
  type row = {
    n : Thread_no.t;
    revision : Revision_no.t;
    path : string;
    side : Side.t;
    first : int;
    last : int;
    quoted : string;
    created_by : Author.t;
    created_at : Time.t;
  }

  let next_no_sql =
    Db.Sql.v "SELECT coalesce(max(n), 0) + 1 FROM threads WHERE review = ?"

  let next_no db rid = Thread_no.of_int (next_no db next_no_sql rid)

  let insert_sql =
    Db.Sql.v
      "INSERT INTO threads (review, n, revision, path, side, first_line, \
       last_line, quoted, created_by, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, \
       ?, ?, ?)"

  let insert db (rid : Review_id.t) t =
    Db.exec db insert_sql
      ([
         p_review rid;
         p_thread t.n;
         p_revision t.revision;
         p_text t.path;
         p_text (Side.to_string t.side);
         p_int t.first;
         p_int t.last;
         p_text t.quoted;
       ]
      @ p_author t.created_by
      @ [ p_time t.created_at ])

  let all_sql =
    Db.Sql.v
      {|SELECT n, revision, path, side, first_line, last_line, quoted,
          created_by, created_at
        FROM threads WHERE review = ? ORDER BY created_at, n|}

  let all db (rid : Review_id.t) =
    Db.query db all_sql
      [ p_review rid ]
      (fun r ->
        {
          n = Thread_no.of_int (Db.Col.int r 0);
          revision = c_revision r 1;
          path = Db.Col.text r 2;
          side = c_side r 3;
          first = Db.Col.int r 4;
          last = Db.Col.int r 5;
          quoted = Db.Col.text r 6;
          created_by = c_author r 7;
          created_at = c_time r 8;
        })

  let exists_sql = Db.Sql.v "SELECT 1 FROM threads WHERE review = ? AND n = ?"

  let exists db (rid : Review_id.t) (tn : Thread_no.t) =
    Db.query db exists_sql [ p_review rid; p_thread tn ] (fun _ -> ()) <> []
end

module Comments = struct
  type row = {
    id : Comment_id.t;
    thread : Thread_no.t;
    author : Author.t;
    body : string;
    suggestion : string option;
    batch : Batch_no.t;
    created_at : Time.t;
  }

  let insert_sql =
    Db.Sql.v
      "INSERT INTO comments (review, thread, author, body, suggestion, batch, \
       created_at) VALUES (?, ?, ?, ?, ?, ?, ?)"

  let insert db (rid : Review_id.t) (tn : Thread_no.t) ~author ~body ~suggestion
      ~batch ~created_at =
    Db.exec db insert_sql
      ([ p_review rid; p_thread tn ]
      @ p_author author
      @ [
          p_text body;
          Db.Param.opt p_text suggestion;
          p_batch batch;
          p_time created_at;
        ])

  let all_sql =
    Db.Sql.v
      "SELECT id, thread, author, body, suggestion, batch, created_at FROM \
       comments WHERE review = ? ORDER BY created_at, id"

  let all db (rid : Review_id.t) =
    Db.query db all_sql
      [ p_review rid ]
      (fun r ->
        {
          id = Comment_id.of_int (Db.Col.int r 0);
          thread = Thread_no.of_int (Db.Col.int r 1);
          author = c_author r 2;
          body = Db.Col.text r 3;
          suggestion = Db.Col.text_opt r 4;
          batch = c_batch r 5;
          created_at = c_time r 6;
        })
end

module State_changes = struct
  type row = {
    thread : Thread_no.t;
    author : Author.t;
    state : Thread_state.t;
    revision : Revision_no.t;
    batch : Batch_no.t;
  }

  let insert_sql =
    Db.Sql.v
      "INSERT INTO state_changes (review, thread, author, state, revision, \
       batch, changed_at) VALUES (?, ?, ?, ?, ?, ?, ?)"

  let insert db (rid : Review_id.t) (tn : Thread_no.t) ~author ~state
      ~(revision : Revision_no.t) ~batch ~changed_at =
    Db.exec db insert_sql
      ([ p_review rid; p_thread tn ]
      @ p_author author
      @ [
          p_text (Thread_state.to_string state);
          p_revision revision;
          p_batch batch;
          p_time changed_at;
        ])

  let current_sql =
    Db.Sql.v
      "SELECT state FROM state_changes WHERE review = ? AND thread = ? ORDER \
       BY changed_at DESC, id DESC LIMIT 1"

  let current db (rid : Review_id.t) (tn : Thread_no.t) =
    match
      Db.query db current_sql
        [ p_review rid; p_thread tn ]
        (fun r -> c_thread_state r 0)
    with
    | [ s ] -> s
    | [] -> `Open
    | _ -> failwith "LIMIT 1 returned several rows"

  let all_sql =
    Db.Sql.v
      "SELECT thread, author, state, revision, batch FROM state_changes WHERE \
       review = ? ORDER BY changed_at, id"

  let all db (rid : Review_id.t) =
    Db.query db all_sql
      [ p_review rid ]
      (fun r ->
        {
          thread = Thread_no.of_int (Db.Col.int r 0);
          author = c_author r 1;
          state = c_thread_state r 2;
          revision = c_revision r 3;
          batch = c_batch r 4;
        })
end

module Batches = struct
  type row = {
    n : Batch_no.t;
    author : Author.t;
    verdict : Verdict.t;
    body : string option;
    revision : Revision_no.t;
    submitted_at : Time.t;
  }

  let next_no_sql =
    Db.Sql.v "SELECT coalesce(max(n), 0) + 1 FROM batches WHERE review = ?"

  let next_no db rid = Batch_no.of_int (next_no db next_no_sql rid)

  let insert_sql =
    Db.Sql.v
      "INSERT INTO batches (review, n, author, verdict, body, revision, \
       submitted_at) VALUES (?, ?, ?, ?, ?, ?, ?)"

  let insert db (rid : Review_id.t) b =
    Db.exec db insert_sql
      ([ p_review rid; p_batch b.n ]
      @ p_author b.author
      @ [
          p_text (Verdict.to_string b.verdict);
          Db.Param.opt p_text b.body;
          p_revision b.revision;
          p_time b.submitted_at;
        ])

  let all_sql =
    Db.Sql.v
      "SELECT n, author, verdict, body, revision, submitted_at FROM batches \
       WHERE review = ? ORDER BY submitted_at, n"

  let all db (rid : Review_id.t) =
    Db.query db all_sql
      [ p_review rid ]
      (fun r ->
        {
          n = c_batch r 0;
          author = c_author r 1;
          verdict = c_verdict r 2;
          body = Db.Col.text_opt r 3;
          revision = c_revision r 4;
          submitted_at = c_time r 5;
        })
end

module Drafts = struct
  let need what = function
    | Some x -> x
    | None -> Format.kasprintf failwith "draft entry without its %s" what

  let thread_start r : thread_start =
    {
      path = need "path" (Db.Col.text_opt r 5);
      side = enum "side" Side.of_string (need "side" (Db.Col.text_opt r 6));
      start = need "first line" (Db.Col.int_opt r 7);
      end_ = need "last line" (Db.Col.int_opt r 8);
      quoted = need "quoted lines" (Db.Col.text_opt r 9);
      body = need "body" (Db.Col.text_opt r 11);
      suggestion = Db.Col.text_opt r 12;
    }

  let thread r = Thread_no.of_int (need "thread" (Db.Col.int_opt r 4))

  let reply r : reply =
    {
      thread = thread r;
      body = need "body" (Db.Col.text_opt r 11);
      suggestion = Db.Col.text_opt r 12;
    }

  let state_change r : state_change =
    {
      thread = thread r;
      state =
        enum "thread state" Thread_state.of_string
          (need "state" (Db.Col.text_opt r 10));
      body = Db.Col.text_opt r 11;
    }

  let action_of_row r : draft_action =
    match Db.Col.text r 3 with
    | "start_thread" -> `Start_thread (thread_start r)
    | "reply" -> `Reply (reply r)
    | "set_state" -> `Set_state (state_change r)
    | other ->
        Format.kasprintf failwith "unknown draft entry kind in the database: %s"
          other

  (* The kind column and the columns each kind fills, in schema order from
     thread to suggestion. *)
  let action_params : draft_action -> Db.value list =
    let none = Db.Param.null in
    function
    | `Start_thread (s : thread_start) ->
        [
          p_text "start_thread";
          none;
          p_text s.path;
          p_text (Side.to_string s.side);
          p_int s.start;
          p_int s.end_;
          p_text s.quoted;
          none;
          p_text s.body;
          Db.Param.opt p_text s.suggestion;
        ]
    | `Reply (r : reply) ->
        [
          p_text "reply";
          p_thread r.thread;
          none;
          none;
          none;
          none;
          none;
          none;
          p_text r.body;
          Db.Param.opt p_text r.suggestion;
        ]
    | `Set_state (c : state_change) ->
        [
          p_text "set_state";
          p_thread c.thread;
          none;
          none;
          none;
          none;
          none;
          p_text (Thread_state.to_string c.state);
          Db.Param.opt p_text c.body;
          none;
        ]

  let insert_sql =
    Db.Sql.v
      {|INSERT INTO draft_entries (review, author, revision, drafted_at, kind,
          thread,
          path, side, first_line, last_line, quoted, state, body, suggestion)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)|}

  let insert db (rid : Review_id.t) ~author ~(revision : Revision_no.t)
      ~drafted_at action =
    Db.exec db insert_sql
      ((p_review rid :: p_author author)
      @ [ p_revision revision; p_time drafted_at ]
      @ action_params action);
    Draft_entry_id.of_int (Db.last_insert_rowid db)

  let list_sql =
    Db.Sql.v
      {|SELECT id, revision, drafted_at, kind, thread, path, side, first_line,
          last_line, quoted, state, body, suggestion
        FROM draft_entries WHERE review = ? AND author = ?
        ORDER BY drafted_at, id|}

  let list db (rid : Review_id.t) ~author =
    Db.query db list_sql (p_review rid :: p_author author)
      (fun r : draft_entry ->
        {
          id = Draft_entry_id.of_int (Db.Col.int r 0);
          revision = c_revision r 1;
          drafted_at = c_time r 2;
          action = action_of_row r;
        })

  let delete_sql =
    Db.Sql.v
      "DELETE FROM draft_entries WHERE id = ? AND review = ? AND author = ?"

  let delete db (rid : Review_id.t) ~author (id : Draft_entry_id.t) =
    Db.exec db delete_sql
      (Db.Param.int (Draft_entry_id.to_int id)
      :: p_review rid :: p_author author);
    Db.changes db > 0

  let clear_sql =
    Db.Sql.v "DELETE FROM draft_entries WHERE review = ? AND author = ?"

  let clear db (rid : Review_id.t) ~author =
    Db.exec db clear_sql (p_review rid :: p_author author)
end

module Events = struct
  type kind =
    | Revision_published of Revision_no.t
    | Batch_published of Batch_no.t
    | Review_closed

  type row = { seq : Event_seq.t; kind : kind }

  let insert_sql =
    Db.Sql.v
      "INSERT INTO events (review, kind, revision, batch, author, occurred_at) \
       VALUES (?, ?, ?, ?, ?, ?)"

  let insert db (rid : Review_id.t) kind ~author ~occurred_at =
    let name, revision, batch =
      match kind with
      | Revision_published (n : Revision_no.t) ->
          ("revision", Some (Revision_no.to_int n), None)
      | Batch_published (n : Batch_no.t) ->
          ("batch", None, Some (Batch_no.to_int n))
      | Review_closed -> ("closed", None, None)
    in
    Db.exec db insert_sql
      ([
         p_review rid;
         p_text name;
         Db.Param.opt p_int revision;
         Db.Param.opt p_int batch;
       ]
      @ p_author author
      @ [ p_time occurred_at ])

  let kind_of_row r =
    let missing what =
      Format.kasprintf failwith "event row without its %s" what
    in
    match Db.Col.text r 1 with
    | "revision" -> (
        match Db.Col.int_opt r 2 with
        | Some n -> Revision_published (Revision_no.of_int n)
        | None -> missing "revision")
    | "batch" -> (
        match Db.Col.int_opt r 3 with
        | Some n -> Batch_published (Batch_no.of_int n)
        | None -> missing "batch")
    | "closed" -> Review_closed
    | other ->
        Format.kasprintf failwith "unknown event kind in the database: %s" other

  (* Ordered by sequence number rather than time: a cursor needs a value that
     only ever grows. *)
  let after_sql =
    Db.Sql.v
      {|SELECT seq, kind, revision, batch FROM events
        WHERE review = ? AND seq > ? AND author <> ?
        ORDER BY seq|}

  let after db (rid : Review_id.t) ~viewer (from : Event_seq.t) =
    Db.query db after_sql
      ([ p_review rid; p_seq from ] @ p_author viewer)
      (fun r ->
        { seq = Event_seq.of_int (Db.Col.int r 0); kind = kind_of_row r })

  let last_seq_sql =
    Db.Sql.v "SELECT coalesce(max(seq), 0) FROM events WHERE review = ?"

  let last_seq db rid = Event_seq.of_int (next_no db last_seq_sql rid)
end

module Cursors = struct
  let get_sql =
    Db.Sql.v "SELECT seq FROM cursors WHERE review = ? AND author = ?"

  let get db (rid : Review_id.t) viewer =
    match
      Db.query db get_sql (p_review rid :: p_author viewer) (fun r ->
          Event_seq.of_int (Db.Col.int r 0))
    with
    | [ s ] -> s
    | _ -> Event_seq.of_int 0

  let set_sql =
    Db.Sql.v
      {|INSERT INTO cursors (review, author, seq) VALUES (?, ?, ?)
        ON CONFLICT (review, author) DO UPDATE SET seq = excluded.seq|}

  let set db (rid : Review_id.t) viewer (s : Event_seq.t) =
    Db.exec db set_sql ((p_review rid :: p_author viewer) @ [ p_seq s ])
end
