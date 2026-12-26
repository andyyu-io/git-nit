open Database
open Model
open Types
open Columns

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

let delete_written_sql =
  Db.Sql.v
    Ty.(t3 review_id author_name time -->. unit)
    {|
      DELETE FROM draft_entries
      WHERE review = ?
        AND author = ?
        AND drafted_at <= ?
        AND kind <> 'set_state'
    |}

let clear_state_text_sql =
  Db.Sql.v
    Ty.(t3 review_id author_name time -->. unit)
    {|
      UPDATE draft_entries
      SET body = NULL
      WHERE review = ?
        AND author = ?
        AND drafted_at <= ?
        AND kind = 'set_state'
    |}

let clear_written db rid ~author ~until =
  Db.exec db delete_written_sql (rid, author, until);
  Db.exec db clear_state_text_sql (rid, author, until)
