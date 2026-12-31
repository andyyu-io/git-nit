open Database
open Model
open Types
open Columns

type row = {
  id : Review_id.t;
  title : string;
  body : string;
  author : author;
  branch : string;
  base : string;
  state : Review_state.t;
  created_at : Time.t;
  updated_at : Time.t;
  pull_request : pull_request option;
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

let pull_request =
  Ty.custom
    ~encode:(fun (p : pull_request option) ->
      match p with
      | Some p ->
          Ok
            ( Some p.forge,
              Some p.url,
              Some p.number,
              Some p.state,
              Some p.created_at )
      | None -> Ok (None, None, None, None, None))
    ~decode:(function
      | Some forge, Some url, Some number, Some state, Some created_at ->
          Ok (Some ({ forge; url; number; state; created_at } : pull_request))
      | None, None, None, None, None -> Ok None
      | _ -> Error "a pull request's columns must be set together")
    Ty.(
      t5 (option forge_kind) (option string) (option int)
        (option pull_request_state)
        (option time))

(* The state column and the closer columns, which must agree. *)
let state_of id (kind : Review_state_kind.t) closed : (Review_state.t, _) result
    =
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
    product
      (fun
        id
        title
        body
        author
        branch
        base
        kind
        closed
        created_at
        updated_at
        pull_request
      ->
        Result.map
          (fun state ->
            {
              id;
              title;
              body;
              author;
              branch;
              base;
              state;
              created_at;
              updated_at;
              pull_request;
            })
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
    @@ proj time (fun r -> r.updated_at)
    @@ proj pull_request (fun r -> r.pull_request)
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
        created_at,
        updated_at,
        pull_request_forge,
        pull_request_url,
        pull_request_number,
        pull_request_state,
        pull_request_created_at
      FROM reviews
      %s
      LEFT JOIN authors AS closer ON closer.name = reviews.closed_by
    |}
    (with_kind ~table:"reviews" ~column:"author")

let insert_sql =
  Db.Sql.v
    Ty.(
      t2
        (t7 string string author_name string string review_state_kind time)
        pull_request
      -->! review_id)
    {|
      INSERT INTO reviews (
        title,
        body,
        author,
        branch,
        base,
        state,
        created_at,
        pull_request_forge,
        pull_request_url,
        pull_request_number,
        pull_request_state,
        pull_request_created_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      RETURNING id
    |}

let insert db ~title ~body ~author ~branch ~base ~created_at ~pull_request =
  Db.find db insert_sql
    ((title, body, author, branch, base, `Open, created_at), pull_request)

let find_sql =
  Db.Sql.v
    Ty.(review_id -->? row)
    (Format.asprintf {|
      %s
      WHERE id = ?
    |} select)

let find db rid = Db.find_opt db find_sql rid

type many = [ `Zero | `One | `Many ]

(* The statements that list reviews in one order. Each page starts by seeking to
   the cursor in the index on the time it is ordered by, which ends with the
   id, as every index does. *)
type listing = {
  all : (int option, row, many) Db.Sql.t;
  all_after : (Time.t * Review_id.t * int option, row, many) Db.Sql.t;
  in_state : (Review_state_kind.t * int option, row, many) Db.Sql.t;
  in_state_after :
    ( Review_state_kind.t * Time.t * Review_id.t * int option,
      row,
      many )
    Db.Sql.t;
}

let listing ({ sort; direction } : Review_order.t) =
  let column =
    match sort with Created -> "created_at" | Updated -> "updated_at"
  in
  let keyword, comparison =
    match direction with Asc -> ("ASC", ">") | Desc -> ("DESC", "<")
  in
  let after = Format.asprintf "(%s, id) %s (?, ?)" column comparison in
  let sql where =
    Format.asprintf
      {|
        %s
        %s
        ORDER BY %s %s, id %s
        LIMIT coalesce(?, -1)
      |}
      select where column keyword keyword
  in
  {
    all = Db.Sql.v Ty.(option int -->* row) (sql "");
    all_after =
      Db.Sql.v
        Ty.(t3 time review_id (option int) -->* row)
        (sql (Format.asprintf "WHERE %s" after));
    in_state =
      Db.Sql.v
        Ty.(t2 review_state_kind (option int) -->* row)
        (sql "WHERE state = ?");
    in_state_after =
      Db.Sql.v
        Ty.(t4 review_state_kind time review_id (option int) -->* row)
        (sql (Format.asprintf "WHERE state = ? AND %s" after));
  }

let oldest = listing { sort = Created; direction = Asc }
let newest = listing { sort = Created; direction = Desc }
let least_recently_updated = listing { sort = Updated; direction = Asc }
let most_recently_updated = listing { sort = Updated; direction = Desc }

let listing_in ({ sort; direction } : Review_order.t) =
  match (sort, direction) with
  | Created, Asc -> oldest
  | Created, Desc -> newest
  | Updated, Asc -> least_recently_updated
  | Updated, Desc -> most_recently_updated

let list db state order ~(after : Review_cursor.t option) ~limit =
  let listing = listing_in order in
  match (state, after) with
  | None, None -> Db.collect db listing.all limit
  | None, Some { at; id; sort = _ } ->
      Db.collect db listing.all_after (at, id, limit)
  | Some state, None -> Db.collect db listing.in_state (state, limit)
  | Some state, Some { at; id; sort = _ } ->
      Db.collect db listing.in_state_after (state, at, id, limit)

let count_sql =
  Db.Sql.v
    Ty.(review_state_kind -->? int)
    {|
      SELECT reviews
      FROM review_counts
      WHERE state = ?
    |}

let counts db : review_counts =
  let count state = Db.find_opt db count_sql state |> Option.value ~default:0 in
  { open_ = count `Open; approved = count `Approved; closed = count `Closed }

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

let update_sql =
  Db.Sql.v
    Ty.(
      t5 (option review_state_kind) (option string) (option string)
        (option string) review_id
      -->. unit)
    {|
      UPDATE reviews
      SET
        state = coalesce(?, state),
        title = coalesce(?, title),
        body = coalesce(?, body),
        base = coalesce(?, base)
      WHERE id = ?
    |}

let update db ?state ?title ?body ?base rid =
  let state =
    state
    |> Option.map (fun (s : Review_state.live) -> (s :> Review_state_kind.t))
  in
  Db.exec db update_sql (state, title, body, base, rid)

let set_pull_request_sql =
  Db.Sql.v
    Ty.(t6 string string string pull_request_state time review_id -->. unit)
    {|
      UPDATE reviews
      SET
        title = ?,
        body = ?,
        base = ?,
        pull_request_state = ?,
        pull_request_created_at = ?
      WHERE id = ?
    |}

let set_pull_request db rid ~title ~body ~base (p : pull_request) =
  Db.exec db set_pull_request_sql (title, body, base, p.state, p.created_at, rid)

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
