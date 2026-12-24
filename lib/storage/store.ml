open Database
open Model
open Types

type t = Db.t
type tx = Db.tx

let path ~common_dir = Path.(common_dir / "git-nit.db")

let open_ ~sw ~stdenv path last =
  let db = Db.open_ ~sw ~stdenv path in
  let target = List.length Migrations.all in
  match Migrator.run db last ~target Migrations.all with
  | Ok () -> db
  | Error problems ->
      Db.close db;
      Error.fail (Schema_mismatch problems)

let close = Db.close
let read = Db.read
let write = Db.write
let data_version = Db.data_version
let review_id = Ty.id Review_id.of_int Review_id.to_int
let thread_no = Ty.id Thread_no.of_int Thread_no.to_int
let patchset_no = Ty.id Patchset_no.of_int Patchset_no.to_int
let batch_no = Ty.id Batch_no.of_int Batch_no.to_int
let comment_id = Ty.id Comment_id.of_int Comment_id.to_int
let draft_entry_id = Ty.id Draft_entry_id.of_int Draft_entry_id.to_int
let event_seq = Ty.id Event_seq.of_int Event_seq.to_int
let author_name = Ty.text_as Author.of_string Author.to_string

(* The domain's enums, stored by name. *)

let side = Ty.named "side" Side.of_string Side.to_string
let verdict = Ty.named "verdict" Verdict.of_string Verdict.to_string

let review_state_kind =
  Ty.named "review state" Review_state_kind.of_string
    Review_state_kind.to_string

let thread_state =
  Ty.named "thread state" Thread_state.of_string Thread_state.to_string

let author_kind =
  Ty.named "author kind" Author_kind.of_string Author_kind.to_string

(* An author as read: their name, and their kind from [authors], which a
   query joins on the name. Every name that acts has a row there, so a
   missing kind is a broken invariant. *)
let author =
  Ty.custom
    ~encode:(fun (a : author) -> Ok (a.name, Some a.kind))
    ~decode:(function
      | name, Some kind -> Ok ({ name; kind } : author)
      | name, None ->
          Error
            (Format.asprintf "author %a has no row in authors" Author.pp name))
    Ty.(t2 author_name (option author_kind))

(* The join that gives [author] its kind, for a table's column. *)
let with_kind ~table ~column =
  Format.asprintf "LEFT JOIN authors ON authors.name = %s.%s" table column

module Authors = struct
  let kind_sql =
    Db.Sql.v
      Ty.(author_name -->? author_kind)
      {|
        SELECT kind
        FROM authors
        WHERE name = ?
      |}

  let kind db name = Db.find_opt db kind_sql name

  let insert_sql =
    Db.Sql.v
      Ty.(t2 author_name author_kind -->. unit)
      {|
        INSERT INTO authors (name, kind)
        VALUES (?, ?)
      |}

  let insert db (a : author) = Db.exec db insert_sql (a.name, a.kind)

  let all_sql =
    Db.Sql.v
      Ty.(unit -->* author)
      {|
        SELECT name, kind
        FROM authors
        ORDER BY name
      |}

  let all db = Db.collect db all_sql ()
end

module Reviews = struct
  type row = {
    id : Review_id.t;
    title : string;
    body : string;
    author : author;
    branch : string;
    base : string;
    state : Review_state.t;
    created_at : Time.t;
  }

  (* Who closed it, their kind from the join [select] names [closer], and
     when: all three or none. *)
  let closure =
    Ty.custom
      ~encode:(fun (c : closure option) ->
        match c with
        | Some c -> Ok (Some c.by.name, Some c.by.kind, Some c.at)
        | None -> Ok (None, None, None))
      ~decode:(function
        | Some name, Some kind, Some at ->
            Ok (Some ({ by = { name; kind }; at } : closure))
        | None, None, None -> Ok None
        | Some name, None, _ ->
            Error
              (Format.asprintf "author %a has no row in authors" Author.pp name)
        | Some _, Some _, None | None, _, Some _ | None, Some _, None ->
            Error "a review's closed_by and closed_at must be set together")
      Ty.(t3 (option author_name) (option author_kind) (option time))

  (* The state column and the closer columns, which must agree. *)
  let state_of id (kind : Review_state_kind.t) closed :
      (Review_state.t, _) result =
    match (kind, closed) with
    | `Closed, Some c -> Ok (`Closed c)
    | `Open, None -> Ok `Open
    | `Approved, None -> Ok `Approved
    | `Closed, None ->
        Error (Format.asprintf "review %a is closed by no one" Review_id.pp id)
    | (`Open | `Approved), Some _ ->
        Error
          (Format.asprintf "review %a is %a but has a closer" Review_id.pp id
             Review_state_kind.pp kind)

  let row =
    Ty.(
      product (fun id title body author branch base kind closed created_at ->
          Result.map
            (fun state ->
              { id; title; body; author; branch; base; state; created_at })
            (state_of id kind closed))
      @@ proj review_id (fun r -> r.id)
      @@ proj string (fun r -> r.title)
      @@ proj string (fun r -> r.body)
      @@ proj author (fun r -> r.author)
      @@ proj string (fun r -> r.branch)
      @@ proj string (fun r -> r.base)
      @@ proj review_state_kind (fun r -> Review_state.kind r.state)
      @@ proj closure (fun r -> Review_state.closure r.state)
      @@ proj time (fun r -> r.created_at)
      @@ proj_end)

  let select =
    Format.asprintf
      {|
        SELECT
          id,
          title,
          body,
          author,
          authors.kind,
          branch,
          base,
          state,
          closed_by,
          closer.kind,
          closed_at,
          created_at
        FROM reviews
        %s
        LEFT JOIN authors AS closer ON closer.name = reviews.closed_by
      |}
      (with_kind ~table:"reviews" ~column:"author")

  let insert_sql =
    Db.Sql.v
      Ty.(
        t7 string string author_name string string review_state_kind time
        -->! review_id)
      {|
        INSERT INTO reviews (
          title,
          body,
          author,
          branch,
          base,
          state,
          created_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?)
        RETURNING id
      |}

  let insert db ~title ~body ~author ~branch ~base ~created_at =
    Db.find db insert_sql (title, body, author, branch, base, `Open, created_at)

  let find_sql =
    Db.Sql.v
      Ty.(review_id -->? row)
      (Format.asprintf {|
        %s
        WHERE id = ?
      |} select)

  let find db rid = Db.find_opt db find_sql rid

  let all_sql =
    Db.Sql.v
      Ty.(unit -->* row)
      (Format.asprintf
         {|
           %s
           ORDER BY created_at, id
         |}
         select)

  let in_state_sql =
    Db.Sql.v
      Ty.(review_state_kind -->* row)
      (Format.asprintf
         {|
           %s
           WHERE state = ?
           ORDER BY created_at, id
         |}
         select)

  let list db = function
    | None -> Db.collect db all_sql ()
    | Some s -> Db.collect db in_state_sql s

  (* The condition is written as in [one_live_review_per_branch], so the
     query can use that index. *)
  let live_on_branch_sql =
    Db.Sql.v
      Ty.(string -->* review_id)
      {|
        SELECT id
        FROM reviews
        WHERE branch = ?
          AND state <> 'closed'
      |}

  let live_on_branch db branch =
    match Db.collect db live_on_branch_sql branch with
    | [ id ] -> Some id
    | [] -> None
    | _ -> Format.kasprintf failwith "several live reviews on branch %s" branch

  let set_state_sql =
    Db.Sql.v
      Ty.(t2 review_state_kind review_id -->. unit)
      {|
        UPDATE reviews
        SET state = ?
        WHERE id = ?
      |}

  let set_state db rid (s : Review_state.live) =
    Db.exec db set_state_sql ((s :> Review_state_kind.t), rid)

  let set_body_sql =
    Db.Sql.v
      Ty.(t2 string review_id -->. unit)
      {|
        UPDATE reviews
        SET body = ?
        WHERE id = ?
      |}

  let set_body db rid body = Db.exec db set_body_sql (body, rid)

  let close_sql =
    Db.Sql.v
      Ty.(t4 review_state_kind author_name time review_id -->. unit)
      {|
        UPDATE reviews
        SET state = ?, closed_by = ?, closed_at = ?
        WHERE id = ?
      |}

  let close db rid (c : closure) =
    Db.exec db close_sql (`Closed, c.by.name, c.at, rid)
end

module Patchsets = struct
  let patchset =
    Ty.(
      product (fun n base head seen_at ->
          Ok ({ n; base; head; seen_at } : patchset))
      @@ proj patchset_no (fun (r : patchset) -> r.n)
      @@ proj oid (fun (r : patchset) -> r.base)
      @@ proj oid (fun (r : patchset) -> r.head)
      @@ proj time (fun (r : patchset) -> r.seen_at)
      @@ proj_end)

  let all_sql =
    Db.Sql.v
      Ty.(review_id -->* patchset)
      {|
        SELECT n, base, head, seen_at
        FROM patchsets
        WHERE review = ?
        ORDER BY seen_at, n
      |}

  let all db rid = Db.collect db all_sql rid

  let insert_sql =
    Db.Sql.v
      Ty.(t2 review_id patchset -->. unit)
      {|
        INSERT INTO patchsets (review, n, base, head, seen_at)
        VALUES (?, ?, ?, ?, ?)
      |}

  let insert db rid patchset = Db.exec db insert_sql (rid, patchset)
end

let next_no_of table =
  Db.Sql.v
    Ty.(review_id -->! int)
    (Format.asprintf
       {|
         SELECT coalesce(max(n), 0) + 1
         FROM %s
         WHERE review = ?
       |}
       table)

module Threads = struct
  type row = {
    n : Thread_no.t;
    patchset : Patchset_no.t;
    path : Path.t;
    side : Side.t;
    first : Line.t;
    last : Line.t;
    quoted : string;
    created_by : author;
    created_at : Time.t;
  }

  let columns make created_by =
    Ty.(
      product make
      @@ proj thread_no (fun r -> r.n)
      @@ proj patchset_no (fun r -> r.patchset)
      @@ proj path (fun r -> r.path)
      @@ proj side (fun r -> r.side)
      @@ proj line (fun r -> r.first)
      @@ proj line (fun r -> r.last)
      @@ proj string (fun r -> r.quoted)
      @@ created_by
      @@ proj time (fun r -> r.created_at)
      @@ proj_end)

  let row =
    columns
      (fun n patchset path side first last quoted created_by created_at ->
        Ok
          {
            n;
            patchset;
            path;
            side;
            first;
            last;
            quoted;
            created_by;
            created_at;
          })
      (Ty.proj author (fun r -> r.created_by))

  (* What is written: the author's name, without the kind [authors] holds. *)
  let stored =
    columns
      (fun _ _ _ _ _ _ _ _ _ -> Error "Threads.stored is only written")
      (Ty.proj author_name (fun r -> r.created_by.name))

  let next_no_sql = next_no_of "threads"
  let next_no db rid = Thread_no.of_int (Db.find db next_no_sql rid)

  let insert_sql =
    Db.Sql.v
      Ty.(t2 review_id stored -->. unit)
      {|
        INSERT INTO threads (
          review,
          n,
          patchset,
          path,
          side,
          first_line,
          last_line,
          quoted,
          created_by,
          created_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      |}

  let insert db rid t = Db.exec db insert_sql (rid, t)

  let all_sql =
    Db.Sql.v
      Ty.(review_id -->* row)
      (Format.asprintf
         {|
           SELECT
             n,
             patchset,
             path,
             side,
             first_line,
             last_line,
             quoted,
             created_by,
             authors.kind,
             created_at
           FROM threads
           %s
           WHERE review = ?
           ORDER BY created_at, n
         |}
         (with_kind ~table:"threads" ~column:"created_by"))

  let all db rid = Db.collect db all_sql rid

  let exists_sql =
    Db.Sql.v
      Ty.(t2 review_id thread_no -->? int)
      {|
        SELECT 1
        FROM threads
        WHERE review = ?
          AND n = ?
      |}

  let exists db rid tn = Option.is_some (Db.find_opt db exists_sql (rid, tn))
end

module Comments = struct
  type row = {
    id : Comment_id.t;
    thread : Thread_no.t;
    author : author;
    body : string;
    suggestion : string option;
    batch : Batch_no.t;
    created_at : Time.t;
  }

  let row =
    Ty.(
      product (fun id thread author body suggestion batch created_at ->
          Ok { id; thread; author; body; suggestion; batch; created_at })
      @@ proj comment_id (fun r -> r.id)
      @@ proj thread_no (fun r -> r.thread)
      @@ proj author (fun r -> r.author)
      @@ proj string (fun r -> r.body)
      @@ proj (option string) (fun r -> r.suggestion)
      @@ proj batch_no (fun r -> r.batch)
      @@ proj time (fun r -> r.created_at)
      @@ proj_end)

  let insert_sql =
    Db.Sql.v
      Ty.(
        t7 review_id thread_no author_name string (option string) batch_no time
        -->. unit)
      {|
        INSERT INTO comments (
          review,
          thread,
          author,
          body,
          suggestion,
          batch,
          created_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?)
      |}

  let insert db rid tn ~author ~body ~suggestion ~batch ~created_at =
    Db.exec db insert_sql (rid, tn, author, body, suggestion, batch, created_at)

  let all_sql =
    Db.Sql.v
      Ty.(review_id -->* row)
      (Format.asprintf
         {|
           SELECT
             id,
             thread,
             author,
             authors.kind,
             body,
             suggestion,
             batch,
             created_at
           FROM comments
           %s
           WHERE review = ?
           ORDER BY created_at, id
         |}
         (with_kind ~table:"comments" ~column:"author"))

  let all db rid = Db.collect db all_sql rid

  let in_thread tn rows =
    rows |> List.filter (fun r -> Thread_no.equal r.thread tn)

  let in_batch bn rows =
    rows |> List.filter (fun r -> Batch_no.equal r.batch bn)
end

module State_changes = struct
  type row = {
    thread : Thread_no.t;
    author : author;
    state : Thread_state.t;
    patchset : Patchset_no.t;
    batch : Batch_no.t;
  }

  let row =
    Ty.(
      product (fun thread author state patchset batch ->
          Ok { thread; author; state; patchset; batch })
      @@ proj thread_no (fun r -> r.thread)
      @@ proj author (fun r -> r.author)
      @@ proj thread_state (fun r -> r.state)
      @@ proj patchset_no (fun r -> r.patchset)
      @@ proj batch_no (fun r -> r.batch)
      @@ proj_end)

  let insert_sql =
    Db.Sql.v
      Ty.(
        t7 review_id thread_no author_name thread_state patchset_no batch_no
          time
        -->. unit)
      {|
        INSERT INTO state_changes (
          review,
          thread,
          author,
          state,
          patchset,
          batch,
          changed_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?)
      |}

  let insert db rid tn ~author ~state ~patchset ~batch ~changed_at =
    Db.exec db insert_sql (rid, tn, author, state, patchset, batch, changed_at)

  let select =
    Format.asprintf
      {|
        SELECT thread, author, authors.kind, state, patchset, batch
        FROM state_changes
        %s
      |}
      (with_kind ~table:"state_changes" ~column:"author")

  let latest_sql =
    Db.Sql.v
      Ty.(t2 review_id thread_no -->? row)
      (Format.asprintf
         {|
           %s
           WHERE review = ?
             AND thread = ?
           ORDER BY changed_at DESC, id DESC
           LIMIT 1
         |}
         select)

  let latest db rid tn = Db.find_opt db latest_sql (rid, tn)

  let current db rid tn =
    match latest db rid tn with Some change -> change.state | None -> `Open

  let all_sql =
    Db.Sql.v
      Ty.(review_id -->* row)
      (Format.asprintf
         {|
           %s
           WHERE review = ?
           ORDER BY changed_at, id
         |}
         select)

  let all db rid = Db.collect db all_sql rid

  let in_thread tn rows =
    rows |> List.filter (fun r -> Thread_no.equal r.thread tn)

  let in_batch bn rows =
    rows |> List.filter (fun r -> Batch_no.equal r.batch bn)
end

module Batches = struct
  type row = {
    n : Batch_no.t;
    author : author;
    verdict : Verdict.t;
    body : string option;
    patchset : Patchset_no.t;
    submitted_at : Time.t;
  }

  let columns make author =
    Ty.(
      product make
      @@ proj batch_no (fun r -> r.n)
      @@ author
      @@ proj verdict (fun r -> r.verdict)
      @@ proj (option string) (fun r -> r.body)
      @@ proj patchset_no (fun r -> r.patchset)
      @@ proj time (fun r -> r.submitted_at)
      @@ proj_end)

  let row =
    columns
      (fun n author verdict body patchset submitted_at ->
        Ok { n; author; verdict; body; patchset; submitted_at })
      (Ty.proj author (fun r -> r.author))

  (* What is written: the author's name, without the kind [authors] holds. *)
  let stored =
    columns
      (fun _ _ _ _ _ _ -> Error "Batches.stored is only written")
      (Ty.proj author_name (fun r -> r.author.name))

  let next_no_sql = next_no_of "batches"
  let next_no db rid = Batch_no.of_int (Db.find db next_no_sql rid)

  let insert_sql =
    Db.Sql.v
      Ty.(t2 review_id stored -->. unit)
      {|
        INSERT INTO batches (
          review,
          n,
          author,
          verdict,
          body,
          patchset,
          submitted_at
        )
        VALUES (?, ?, ?, ?, ?, ?, ?)
      |}

  let insert db rid b = Db.exec db insert_sql (rid, b)

  let all_sql =
    Db.Sql.v
      Ty.(review_id -->* row)
      (Format.asprintf
         {|
           SELECT n, author, authors.kind, verdict, body, patchset, submitted_at
           FROM batches
           %s
           WHERE review = ?
           ORDER BY submitted_at, n
         |}
         (with_kind ~table:"batches" ~column:"author"))

  let all db rid = Db.collect db all_sql rid
end

module Drafts = struct
  type start = { thread : New_thread.t; quoted : string }

  type action =
    [ `Start_thread of start | `Reply of reply | `Set_state of state_change ]

  type row = {
    id : Draft_entry_id.t;
    patchset : Patchset_no.t;
    drafted_at : Time.t;
    action : action;
  }

  (* The columns from kind to suggestion, which each kind of entry fills
     differently. *)
  type columns = {
    kind : string;
    thread : Thread_no.t option;
    path : Path.t option;
    side : Side.t option;
    first : Line.t option;
    last : Line.t option;
    quoted : string option;
    state : Thread_state.t option;
    body : string option;
    suggestion : string option;
  }

  let columns =
    Ty.(
      product
        (fun kind thread path side first last quoted state body suggestion ->
          Ok
            {
              kind;
              thread;
              path;
              side;
              first;
              last;
              quoted;
              state;
              body;
              suggestion;
            })
      @@ proj string (fun c -> c.kind)
      @@ proj (option thread_no) (fun c -> c.thread)
      @@ proj (option path) (fun c -> c.path)
      @@ proj (option side) (fun c -> c.side)
      @@ proj (option line) (fun c -> c.first)
      @@ proj (option line) (fun c -> c.last)
      @@ proj (option string) (fun c -> c.quoted)
      @@ proj (option thread_state) (fun c -> c.state)
      @@ proj (option string) (fun c -> c.body)
      @@ proj (option string) (fun c -> c.suggestion)
      @@ proj_end)

  let empty kind =
    {
      kind;
      thread = None;
      path = None;
      side = None;
      first = None;
      last = None;
      quoted = None;
      state = None;
      body = None;
      suggestion = None;
    }

  let to_columns : action -> columns = function
    | `Start_thread { thread; quoted } ->
        {
          (empty "start_thread") with
          path = Some thread.path;
          side = Some thread.side;
          first = Some thread.lines.first;
          last = Some thread.lines.last;
          quoted = Some quoted;
          body = Some thread.body;
          suggestion = thread.suggestion;
        }
    | `Reply (r : reply) ->
        {
          (empty "reply") with
          thread = Some r.thread;
          body = Some r.body;
          suggestion = r.suggestion;
        }
    | `Set_state (c : state_change) ->
        {
          (empty "set_state") with
          thread = Some c.thread;
          state = Some c.state;
          body = c.body;
        }

  let need what =
    Option.to_result ~none:(Format.asprintf "a draft entry without its %s" what)

  let of_columns c : (action, string) result =
    let ( let* ) = Result.bind in
    match c.kind with
    | "start_thread" ->
        let* path = need "path" c.path in
        let* side = need "side" c.side in
        let* first = need "first line" c.first in
        let* last = need "last line" c.last in
        let* quoted = need "quoted lines" c.quoted in
        let* body = need "body" c.body in
        Ok
          (`Start_thread
             {
               thread =
                 {
                   path;
                   side;
                   lines = { first; last };
                   body;
                   suggestion = c.suggestion;
                 };
               quoted;
             })
    | "reply" ->
        let* thread = need "thread" c.thread in
        let* body = need "body" c.body in
        Ok (`Reply { thread; body; suggestion = c.suggestion })
    | "set_state" ->
        let* thread = need "thread" c.thread in
        let* state = need "state" c.state in
        Ok (`Set_state { thread; state; body = c.body })
    | other -> Error (Format.asprintf "unknown draft entry kind: %s" other)

  let action =
    Ty.custom ~encode:(fun a -> Ok (to_columns a)) ~decode:of_columns columns

  let row =
    Ty.(
      product (fun id patchset drafted_at action ->
          Ok { id; patchset; drafted_at; action })
      @@ proj draft_entry_id (fun r -> r.id)
      @@ proj patchset_no (fun r -> r.patchset)
      @@ proj time (fun r -> r.drafted_at)
      @@ proj action (fun r -> r.action)
      @@ proj_end)

  let insert_sql =
    Db.Sql.v
      Ty.(t5 review_id author_name patchset_no time action -->! draft_entry_id)
      {|
        INSERT INTO draft_entries (
          review,
          author,
          patchset,
          drafted_at,
          kind,
          thread,
          path,
          side,
          first_line,
          last_line,
          quoted,
          state,
          body,
          suggestion
        )
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        RETURNING id
      |}

  let insert db rid ~author ~patchset ~drafted_at action =
    Db.find db insert_sql (rid, author, patchset, drafted_at, action)

  let select =
    {|
        SELECT
          id,
          patchset,
          drafted_at,
          kind,
          thread,
          path,
          side,
          first_line,
          last_line,
          quoted,
          state,
          body,
          suggestion
        FROM draft_entries
      |}

  let find_sql =
    Db.Sql.v
      Ty.(t3 draft_entry_id review_id author_name -->? row)
      (Format.asprintf
         {|
           %s
           WHERE id = ?
             AND review = ?
             AND author = ?
         |}
         select)

  let find db rid ~author id = Db.find_opt db find_sql (id, rid, author)

  let list_sql =
    Db.Sql.v
      Ty.(t2 review_id author_name -->* row)
      (Format.asprintf
         {|
           %s
           WHERE review = ?
             AND author = ?
           ORDER BY drafted_at, id
         |}
         select)

  let list db rid ~author = Db.collect db list_sql (rid, author)

  let set_body_sql =
    Db.Sql.v
      Ty.(t4 string draft_entry_id review_id author_name -->. unit)
      {|
        UPDATE draft_entries
        SET body = ?
        WHERE id = ?
          AND review = ?
          AND author = ?
      |}

  let set_body db rid ~author id body =
    Db.affected db set_body_sql (body, id, rid, author) > 0

  let delete_sql =
    Db.Sql.v
      Ty.(t3 draft_entry_id review_id author_name -->. unit)
      {|
        DELETE FROM draft_entries
        WHERE id = ?
          AND review = ?
          AND author = ?
      |}

  let delete db rid ~author id = Db.affected db delete_sql (id, rid, author) > 0

  let clear_sql =
    Db.Sql.v
      Ty.(t2 review_id author_name -->. unit)
      {|
        DELETE FROM draft_entries
        WHERE review = ?
          AND author = ?
      |}

  let clear db rid ~author = Db.exec db clear_sql (rid, author)
end

module Events = struct
  type kind =
    | Patchset_published of Patchset_no.t
    | Batch_published of Batch_no.t
    | Review_closed

  type row = { seq : Event_seq.t; review : Review_id.t; kind : kind }

  let encode = function
    | Patchset_published n -> Ok ("patchset", Some n, None)
    | Batch_published n -> Ok ("batch", None, Some n)
    | Review_closed -> Ok ("closed", None, None)

  let decode = function
    | "patchset", Some n, None -> Ok (Patchset_published n)
    | "batch", None, Some n -> Ok (Batch_published n)
    | "closed", None, None -> Ok Review_closed
    | name, _, _ -> Error (Format.asprintf "a malformed %s event" name)

  let kind =
    Ty.(
      custom ~encode ~decode (t3 string (option patchset_no) (option batch_no)))

  let insert_sql =
    Db.Sql.v
      Ty.(t4 review_id kind author_name time -->. unit)
      {|
        INSERT INTO events (
          review,
          kind,
          patchset,
          batch,
          author,
          occurred_at
        )
        VALUES (?, ?, ?, ?, ?, ?)
      |}

  let insert db rid kind ~author ~occurred_at =
    Db.exec db insert_sql (rid, kind, author, occurred_at)

  let row =
    Ty.(
      product (fun seq review kind -> Ok { seq; review; kind })
      @@ proj event_seq (fun r -> r.seq)
      @@ proj review_id (fun r -> r.review)
      @@ proj kind (fun r -> r.kind)
      @@ proj_end)

  (* Ordered by sequence number rather than time: a cursor needs a value that
     only ever grows. *)
  let after_sql =
    Db.Sql.v
      Ty.(t3 review_id event_seq author_name -->* row)
      {|
        SELECT seq, review, kind, patchset, batch
        FROM events
        WHERE review = ?
          AND seq > ?
          AND author <> ?
        ORDER BY seq
      |}

  let after db rid ~viewer from = Db.collect db after_sql (rid, from, viewer)

  let since_sql =
    Db.Sql.v
      Ty.(t2 event_seq int -->* row)
      {|
        SELECT seq, review, kind, patchset, batch
        FROM events
        WHERE seq > ?
        ORDER BY seq
        LIMIT ?
      |}

  let since db from ~limit = Db.collect db since_sql (from, limit)

  let latest_sql =
    Db.Sql.v
      Ty.(unit -->! event_seq)
      {|
        SELECT coalesce(max(seq), 0)
        FROM events
      |}

  let latest db = Db.find db latest_sql ()
end

module Cursors = struct
  let get_sql =
    Db.Sql.v
      Ty.(t2 review_id author_name -->? event_seq)
      {|
        SELECT seq
        FROM cursors
        WHERE review = ?
          AND author = ?
      |}

  let get db rid viewer =
    Db.find_opt db get_sql (rid, viewer)
    |> Option.value ~default:(Event_seq.of_int 0)

  let advance_sql =
    Db.Sql.v
      Ty.(t3 review_id author_name event_seq -->. unit)
      {|
        INSERT INTO cursors (review, author, seq)
        VALUES (?, ?, ?)
        ON CONFLICT (review, author) DO UPDATE SET seq = max(seq, excluded.seq)
      |}

  let advance db rid viewer s = Db.exec db advance_sql (rid, viewer, s)
end

module Viewed_files = struct
  type row = { path : Path.t; blobs : file_blobs; viewed_at : Time.t }

  let old_blob = function
    | `Added _ -> None
    | `Deleted b -> Some b
    | `Changed ({ old_blob; _ } : changed_blobs) -> Some old_blob

  let new_blob = function
    | `Added b -> Some b
    | `Deleted _ -> None
    | `Changed ({ new_blob; _ } : changed_blobs) -> Some new_blob

  let blobs path old_blob new_blob =
    match (old_blob, new_blob) with
    | None, Some b -> Ok (`Added b)
    | Some b, None -> Ok (`Deleted b)
    | Some old_blob, Some new_blob -> Ok (`Changed { old_blob; new_blob })
    | None, None ->
        Error (Format.asprintf "viewed file %a has neither blob" Path.pp path)

  let row =
    Ty.(
      product (fun path old_blob new_blob viewed_at ->
          Result.map
            (fun blobs -> { path; blobs; viewed_at })
            (blobs path old_blob new_blob))
      @@ proj path (fun r -> r.path)
      @@ proj (option blob_id) (fun r -> old_blob r.blobs)
      @@ proj (option blob_id) (fun r -> new_blob r.blobs)
      @@ proj time (fun r -> r.viewed_at)
      @@ proj_end)

  let set_sql =
    Db.Sql.v
      Ty.(t3 review_id author_name row -->. unit)
      {|
        INSERT INTO viewed_files (
          review,
          viewer,
          path,
          old_blob,
          new_blob,
          viewed_at
        )
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT (review, viewer, path) DO UPDATE SET
          old_blob = excluded.old_blob,
          new_blob = excluded.new_blob,
          viewed_at = excluded.viewed_at
      |}

  let set db rid ~viewer r = Db.exec db set_sql (rid, viewer, r)

  let delete_sql =
    Db.Sql.v
      Ty.(t3 review_id author_name path -->. unit)
      {|
        DELETE FROM viewed_files
        WHERE review = ?
          AND viewer = ?
          AND path = ?
      |}

  let delete db rid ~viewer path = Db.exec db delete_sql (rid, viewer, path)

  let all_sql =
    Db.Sql.v
      Ty.(t2 review_id author_name -->* row)
      {|
        SELECT path, old_blob, new_blob, viewed_at
        FROM viewed_files
        WHERE review = ?
          AND viewer = ?
        ORDER BY viewed_at, path
      |}

  let all db rid ~viewer = Db.collect db all_sql (rid, viewer)
end
