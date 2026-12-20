open Types

type t = { db : Db.t; lock : Eio.Mutex.t }
type tx = Db.t

let path ~common_dir = Filename.concat common_dir "git-nit.db"

let schema_v1 =
  [
    {|CREATE TABLE reviews (
        id INTEGER PRIMARY KEY, title TEXT NOT NULL, body TEXT NOT NULL,
        author TEXT NOT NULL,
        branch TEXT NOT NULL, base TEXT NOT NULL, state TEXT NOT NULL,
        created_at TEXT NOT NULL)|};
    {|CREATE UNIQUE INDEX one_live_review_per_branch
        ON reviews (branch) WHERE state <> 'closed'|};
    {|CREATE TABLE revisions (
        review INTEGER NOT NULL REFERENCES reviews (id), n INTEGER NOT NULL,
        base TEXT NOT NULL, head TEXT NOT NULL, at TEXT NOT NULL,
        PRIMARY KEY (review, n))|};
    {|CREATE TABLE batches (
        review INTEGER NOT NULL REFERENCES reviews (id), n INTEGER NOT NULL,
        author TEXT NOT NULL,
        verdict TEXT NOT NULL, body TEXT, revision INTEGER NOT NULL,
        at TEXT NOT NULL,
        PRIMARY KEY (review, n))|};
    {|CREATE TABLE threads (
        review INTEGER NOT NULL REFERENCES reviews (id), n INTEGER NOT NULL,
        revision INTEGER NOT NULL, path TEXT NOT NULL, side TEXT NOT NULL,
        first_line INTEGER NOT NULL, last_line INTEGER NOT NULL,
        quoted TEXT NOT NULL,
        created_by TEXT NOT NULL,
        PRIMARY KEY (review, n))|};
    {|CREATE TABLE comments (
        id INTEGER PRIMARY KEY, review INTEGER NOT NULL,
        thread INTEGER NOT NULL,
        author TEXT NOT NULL,
        body TEXT NOT NULL, suggestion TEXT, batch INTEGER, at TEXT NOT NULL,
        FOREIGN KEY (review, thread) REFERENCES threads (review, n))|};
    {|CREATE TABLE state_changes (
        id INTEGER PRIMARY KEY, review INTEGER NOT NULL,
        thread INTEGER NOT NULL,
        author TEXT NOT NULL,
        state TEXT NOT NULL, revision INTEGER NOT NULL, batch INTEGER,
        at TEXT NOT NULL,
        FOREIGN KEY (review, thread) REFERENCES threads (review, n))|};
    {|CREATE TABLE events (
        seq INTEGER PRIMARY KEY,
        review INTEGER NOT NULL REFERENCES reviews (id), kind TEXT NOT NULL,
        revision INTEGER, batch INTEGER,
        author TEXT NOT NULL,
        at TEXT NOT NULL)|};
    {|CREATE TABLE cursors (
        review INTEGER NOT NULL REFERENCES reviews (id),
        author TEXT NOT NULL,
        seq INTEGER NOT NULL,
        PRIMARY KEY (review, author))|};
  ]

let migrate db =
  Db.immediate db (fun () ->
      let version =
        Db.query_one db "PRAGMA user_version" [] (fun r -> Db.Col.int r 0)
      in
      if version < 1 then begin
        List.iter (fun sql -> Db.exec db sql []) schema_v1;
        Db.exec db "PRAGMA user_version = 1" []
      end)

let open_ file =
  let db =
    Eio_unix.run_in_systhread (fun () ->
        let db = Db.open_ file in
        migrate db;
        db)
  in
  { db; lock = Eio.Mutex.create () }

let in_systhread t f =
  Eio.Mutex.use_ro t.lock (fun () ->
      Eio_unix.run_in_systhread (fun () -> f t.db))

let close t = in_systhread t Db.close
let read t f = in_systhread t (fun db -> Db.deferred db (fun () -> f db))
let write t f = in_systhread t (fun db -> Db.immediate db (fun () -> f db))

let data_version db =
  Db.query_one db "PRAGMA data_version" [] (fun r -> Db.Col.int r 0)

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

let c_review_state r i =
  enum "review state" Review_state.of_string (Db.Col.text r i)

let c_thread_state r i =
  enum "thread state" Thread_state.of_string (Db.Col.text r i)

let c_side r i = enum "side" Side.of_string (Db.Col.text r i)
let c_verdict r i = enum "verdict" Verdict.of_string (Db.Col.text r i)
let c_batch_opt r i = Option.map Batch_no.of_int (Db.Col.int_opt r i)

let next_no db sql (rid : Review_id.t) =
  Db.query_one db sql [ p_review rid ] (fun r -> Db.Col.int r 0)

(* Rows visible to a viewer: published, or the viewer's own drafts. *)
let visible_clause = "review = ? AND (batch IS NOT NULL OR (author = ?))"
let visible_params (rid : Review_id.t) viewer = p_review rid :: p_author viewer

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

  let columns = "id, title, body, author, branch, base, state, created_at"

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

  let insert db ~title ~body ~author ~branch ~base ~at =
    Db.exec db
      "INSERT INTO reviews (title, body, author, branch, base, state, \
       created_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
      ([ p_text title; p_text body ]
      @ p_author author
      @ [
          p_text branch;
          p_text base;
          p_text (Review_state.to_string `Open);
          p_time at;
        ]);
    Review_id.of_int (Db.last_insert_rowid db)

  let find db (rid : Review_id.t) =
    match
      Db.query db
        (Format.asprintf "SELECT %s FROM reviews WHERE id = ?" columns)
        [ p_review rid ]
        of_row
    with
    | [ r ] -> Some r
    | _ -> None

  let list db = function
    | None ->
        Db.query db
          (Format.asprintf "SELECT %s FROM reviews ORDER BY id" columns)
          [] of_row
    | Some s ->
        Db.query db
          (Format.asprintf "SELECT %s FROM reviews WHERE state = ? ORDER BY id"
             columns)
          [ p_text (Review_state.to_string s) ]
          of_row

  let live_on_branch db branch =
    match
      Db.query db "SELECT id FROM reviews WHERE branch = ? AND state <> ?"
        [ p_text branch; p_text (Review_state.to_string `Closed) ]
        (fun r -> Review_id.of_int (Db.Col.int r 0))
    with
    | [ id ] -> Some id
    | [] -> None
    | _ -> Format.kasprintf failwith "several live reviews on branch %s" branch

  let set_state db (rid : Review_id.t) s =
    Db.exec db "UPDATE reviews SET state = ? WHERE id = ?"
      [ p_text (Review_state.to_string s); p_review rid ]
end

module Revisions = struct
  let all db (rid : Review_id.t) =
    Db.query db
      "SELECT n, base, head, at FROM revisions WHERE review = ? ORDER BY n"
      [ p_review rid ]
      (fun r : revision ->
        {
          n = Revision_no.of_int (Db.Col.int r 0);
          base = c_oid r 1;
          head = c_oid r 2;
          at = c_time r 3;
        })

  let insert db (rid : Review_id.t) (rev : revision) =
    Db.exec db
      "INSERT INTO revisions (review, n, base, head, at) VALUES (?, ?, ?, ?, ?)"
      [
        p_review rid;
        p_revision rev.n;
        p_oid rev.base;
        p_oid rev.head;
        p_time rev.at;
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
  }

  let next_no db rid =
    Thread_no.of_int
      (next_no db "SELECT coalesce(max(n), 0) + 1 FROM threads WHERE review = ?"
         rid)

  let insert db (rid : Review_id.t) t =
    Db.exec db
      "INSERT INTO threads (review, n, revision, path, side, first_line, \
       last_line, quoted, created_by) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)"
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
      @ p_author t.created_by)

  let visible db (rid : Review_id.t) ~viewer =
    Db.query db
      {|SELECT n, revision, path, side, first_line, last_line, quoted, created_by
        FROM threads t
        WHERE review = ?
          AND ((created_by = ?)
               OR EXISTS (SELECT 1 FROM comments c
                          WHERE c.review = t.review AND c.thread = t.n AND c.batch IS NOT NULL))
        ORDER BY n|}
      (p_review rid :: p_author viewer) (fun r ->
        {
          n = Thread_no.of_int (Db.Col.int r 0);
          revision = Revision_no.of_int (Db.Col.int r 1);
          path = Db.Col.text r 2;
          side = c_side r 3;
          first = Db.Col.int r 4;
          last = Db.Col.int r 5;
          quoted = Db.Col.text r 6;
          created_by = c_author r 7;
        })
end

module Comments = struct
  type row = {
    id : Comment_id.t;
    thread : Thread_no.t;
    author : Author.t;
    body : string;
    suggestion : string option;
    batch : Batch_no.t option;
    at : Time.t;
  }

  let insert db (rid : Review_id.t) (tn : Thread_no.t) ~author ~body ~suggestion
      ~at =
    Db.exec db
      "INSERT INTO comments (review, thread, author, body, suggestion, at) \
       VALUES (?, ?, ?, ?, ?, ?)"
      ([ p_review rid; p_thread tn ]
      @ p_author author
      @ [ p_text body; Db.Param.opt p_text suggestion; p_time at ]);
    Comment_id.of_int (Db.last_insert_rowid db)

  let visible db rid ~viewer =
    Db.query db
      (Format.asprintf
         "SELECT id, thread, author, body, suggestion, batch, at FROM comments \
          WHERE %s ORDER BY id"
         visible_clause) (visible_params rid viewer) (fun r ->
        {
          id = Comment_id.of_int (Db.Col.int r 0);
          thread = Thread_no.of_int (Db.Col.int r 1);
          author = c_author r 2;
          body = Db.Col.text r 3;
          suggestion = Db.Col.text_opt r 4;
          batch = c_batch_opt r 5;
          at = c_time r 6;
        })
end

module State_changes = struct
  type row = {
    thread : Thread_no.t;
    author : Author.t;
    state : Thread_state.t;
    revision : Revision_no.t;
    batch : Batch_no.t option;
  }

  let insert db (rid : Review_id.t) (tn : Thread_no.t) ~author ~state
      ~(revision : Revision_no.t) ~at =
    Db.exec db
      "INSERT INTO state_changes (review, thread, author, state, revision, at) \
       VALUES (?, ?, ?, ?, ?, ?)"
      ([ p_review rid; p_thread tn ]
      @ p_author author
      @ [
          p_text (Thread_state.to_string state); p_revision revision; p_time at;
        ])

  let visible db rid ~viewer =
    Db.query db
      (Format.asprintf
         "SELECT thread, author, state, revision, batch FROM state_changes \
          WHERE %s ORDER BY id"
         visible_clause) (visible_params rid viewer) (fun r ->
        {
          thread = Thread_no.of_int (Db.Col.int r 0);
          author = c_author r 1;
          state = c_thread_state r 2;
          revision = Revision_no.of_int (Db.Col.int r 3);
          batch = c_batch_opt r 4;
        })
end

module Batches = struct
  type row = {
    n : Batch_no.t;
    author : Author.t;
    verdict : Verdict.t;
    body : string option;
    revision : Revision_no.t;
    at : Time.t;
  }

  let next_no db rid =
    Batch_no.of_int
      (next_no db "SELECT coalesce(max(n), 0) + 1 FROM batches WHERE review = ?"
         rid)

  let insert db (rid : Review_id.t) b =
    Db.exec db
      "INSERT INTO batches (review, n, author, verdict, body, revision, at) \
       VALUES (?, ?, ?, ?, ?, ?, ?)"
      ([ p_review rid; p_batch b.n ]
      @ p_author b.author
      @ [
          p_text (Verdict.to_string b.verdict);
          Db.Param.opt p_text b.body;
          p_revision b.revision;
          p_time b.at;
        ])

  let all db (rid : Review_id.t) =
    Db.query db
      "SELECT n, author, verdict, body, revision, at FROM batches WHERE review \
       = ? ORDER BY n"
      [ p_review rid ]
      (fun r ->
        {
          n = Batch_no.of_int (Db.Col.int r 0);
          author = c_author r 1;
          verdict = c_verdict r 2;
          body = Db.Col.text_opt r 3;
          revision = Revision_no.of_int (Db.Col.int r 4);
          at = c_time r 5;
        })

  let publish_drafts db (rid : Review_id.t) ~author (bn : Batch_no.t) =
    let params = p_batch bn :: p_review rid :: p_author author in
    let publish table =
      Db.exec db
        (Format.asprintf
           "UPDATE %s SET batch = ? WHERE review = ? AND author = ? AND batch \
            IS NULL"
           table)
        params;
      Db.changes db
    in
    let comments = publish "comments" in
    let states = publish "state_changes" in
    comments + states
end

module Events = struct
  type kind =
    | Revision_published of Revision_no.t
    | Batch_published of Batch_no.t
    | Review_closed

  type row = { seq : Event_seq.t; kind : kind }

  let insert db (rid : Review_id.t) kind ~author ~at =
    let name, revision, batch =
      match kind with
      | Revision_published (n : Revision_no.t) ->
          ("revision", Some (Revision_no.to_int n), None)
      | Batch_published (n : Batch_no.t) ->
          ("batch", None, Some (Batch_no.to_int n))
      | Review_closed -> ("closed", None, None)
    in
    Db.exec db
      "INSERT INTO events (review, kind, revision, batch, author, at) VALUES \
       (?, ?, ?, ?, ?, ?)"
      ([
         p_review rid;
         p_text name;
         Db.Param.opt p_int revision;
         Db.Param.opt p_int batch;
       ]
      @ p_author author
      @ [ p_time at ])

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

  let after db (rid : Review_id.t) ~viewer (from : Event_seq.t) =
    Db.query db
      {|SELECT seq, kind, revision, batch FROM events
        WHERE review = ? AND seq > ? AND NOT (author = ?)
        ORDER BY seq|}
      ([ p_review rid; p_seq from ] @ p_author viewer)
      (fun r ->
        { seq = Event_seq.of_int (Db.Col.int r 0); kind = kind_of_row r })

  let last_seq db rid =
    Event_seq.of_int
      (next_no db "SELECT coalesce(max(seq), 0) FROM events WHERE review = ?"
         rid)
end

module Cursors = struct
  let get db (rid : Review_id.t) viewer =
    match
      Db.query db "SELECT seq FROM cursors WHERE review = ? AND author = ?"
        (p_review rid :: p_author viewer) (fun r ->
          Event_seq.of_int (Db.Col.int r 0))
    with
    | [ s ] -> s
    | _ -> Event_seq.of_int 0

  let set db (rid : Review_id.t) viewer (s : Event_seq.t) =
    Db.exec db
      {|INSERT INTO cursors (review, author, seq) VALUES (?, ?, ?)
        ON CONFLICT (review, author) DO UPDATE SET seq = excluded.seq|}
      ((p_review rid :: p_author viewer) @ [ p_seq s ])
end
