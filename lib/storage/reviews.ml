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
  latest_verdict : Verdict.t option;
  created_at : Time.t;
  updated_at : Time.t;
}

(* Who closed a review, and when. *)
type closer = { by : author; at : Time.t }

(* Their name, their kind from the join [select] names [closer], and when: all
   three or none. *)
let closer =
  Ty.custom
    ~encode:(fun (c : closer option) ->
      match c with
      | Some c -> Ok (Some c.by.name, Some c.by.kind, Some c.at)
      | None -> Ok (None, None, None))
    ~decode:(function
      | Some name, Some kind, Some at ->
          Ok (Some ({ by = { name; kind }; at } : closer))
      | None, None, None -> Ok None
      | Some name, None, _ ->
          Error
            (Format.asprintf "author %a has no row in authors" Author.pp name)
      | Some _, Some _, None | None, _, Some _ | None, Some _, None ->
          Error "a review's closed_by and closed_at must be set together")
    Ty.(t3 (option author_name) (option author_kind) (option time))

(* The state column and the closer columns, which must agree. *)
let state_of id (kind : Review_state_kind.t) (closer : closer option) :
    (Review_state.t, _) result =
  match (kind, closer) with
  | `Open, None -> Ok `Open
  | ((`Merged | `Cancelled) as outcome), Some { by; at } ->
      Ok (`Closed { outcome; by; at })
  | (`Merged | `Cancelled), None ->
      Error (Format.asprintf "review %a is closed by no one" Review_id.pp id)
  | `Open, Some _ ->
      Error
        (Format.asprintf "review %a is open but has a closer" Review_id.pp id)

let closer_of state =
  Review_state.closure state
  |> Option.map (fun ({ outcome = _; by; at } : closure) -> { by; at })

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
        closer
        latest_verdict
        created_at
        updated_at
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
              latest_verdict;
              created_at;
              updated_at;
            })
          (state_of id kind closer))
    @@ proj review_id (fun r -> r.id)
    @@ proj string (fun r -> r.title)
    @@ proj string (fun r -> r.body)
    @@ proj author (fun r -> r.author)
    @@ proj string (fun r -> r.branch)
    @@ proj string (fun r -> r.base)
    @@ proj review_state_kind (fun r -> Review_state.kind r.state)
    @@ proj closer (fun r -> closer_of r.state)
    @@ proj (option verdict) (fun r -> r.latest_verdict)
    @@ proj time (fun r -> r.created_at)
    @@ proj time (fun r -> r.updated_at)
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
        (
          SELECT batches.verdict
          FROM batches
          WHERE batches.review = reviews.id
            AND batches.verdict IS NOT NULL
          ORDER BY batches.n DESC
          LIMIT 1
        ) AS latest_verdict,
        created_at,
        updated_at
      FROM reviews
      %s
      LEFT JOIN authors AS closer ON closer.name = reviews.closed_by
    |}
    (with_kind ~table:"reviews" ~column:"author")

let insert_sql =
  Db.Sql.v
    Ty.(
      t8 string string author_name string string review_state_kind time time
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
        updated_at
      )
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      RETURNING id
    |}

let insert db ~title ~body ~author ~branch ~base ~created_at =
  Db.find db insert_sql
    (title, body, author, branch, base, `Open, created_at, created_at)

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
   id, as every index does. Each takes what the latest verdict must be, or
   nothing for any. *)
type listing = {
  all : (Latest_verdict.t option * int option, row, many) Db.Sql.t;
  all_after :
    ( Time.t * Review_id.t * Latest_verdict.t option * int option,
      row,
      many )
    Db.Sql.t;
  in_state :
    ( Review_state_kind.t * Latest_verdict.t option * int option,
      row,
      many )
    Db.Sql.t;
  in_state_after :
    ( Review_state_kind.t
      * Time.t
      * Review_id.t
      * Latest_verdict.t option
      * int option,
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
        WHERE %s coalesce(latest_verdict, 'none')
          = coalesce(?, latest_verdict, 'none')
        ORDER BY %s %s, id %s
        LIMIT coalesce(?, -1)
      |}
      select where column keyword keyword
  in
  {
    all =
      Db.Sql.v Ty.(t2 (option latest_verdict) (option int) -->* row) (sql "");
    all_after =
      Db.Sql.v
        Ty.(t4 time review_id (option latest_verdict) (option int) -->* row)
        (sql (Format.asprintf "%s AND" after));
    in_state =
      Db.Sql.v
        Ty.(t3 review_state_kind (option latest_verdict) (option int) -->* row)
        (sql "state = ? AND");
    in_state_after =
      Db.Sql.v
        Ty.(
          t5 review_state_kind time review_id (option latest_verdict)
            (option int)
          -->* row)
        (sql (Format.asprintf "state = ? AND %s AND" after));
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

let list db ?state ?latest_verdict order ~(after : Review_cursor.t option)
    ~limit =
  let listing = listing_in order in
  match (state, after) with
  | None, None -> Db.collect db listing.all (latest_verdict, limit)
  | None, Some { at; id; sort = _ } ->
      Db.collect db listing.all_after (at, id, latest_verdict, limit)
  | Some state, None ->
      Db.collect db listing.in_state (state, latest_verdict, limit)
  | Some state, Some { at; id; sort = _ } ->
      Db.collect db listing.in_state_after (state, at, id, latest_verdict, limit)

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
  { open_ = count `Open; merged = count `Merged; cancelled = count `Cancelled }

(* The condition is written as in [one_open_review_per_branch], so the
   query can use that index. *)
let open_on_branch_sql =
  Db.Sql.v
    Ty.(string -->* review_id)
    {|
      SELECT id
      FROM reviews
      WHERE branch = ?
        AND state = 'open'
    |}

let open_on_branch db branch =
  match Db.collect db open_on_branch_sql branch with
  | [ id ] -> Some id
  | [] -> None
  | _ -> Format.kasprintf failwith "several open reviews on branch %s" branch

let update_sql =
  Db.Sql.v
    Ty.(t4 (option string) (option string) (option string) review_id -->. unit)
    {|
      UPDATE reviews
      SET
        title = coalesce(?, title),
        body = coalesce(?, body),
        base = coalesce(?, base)
      WHERE id = ?
    |}

let update db ?title ?body ?base rid =
  Db.exec db update_sql (title, body, base, rid)

let close_sql =
  Db.Sql.v
    Ty.(t4 review_state_kind author_name time review_id -->. unit)
    {|
      UPDATE reviews
      SET state = ?, closed_by = ?, closed_at = ?
      WHERE id = ?
    |}

let close db rid ({ outcome; by; at } : closure) =
  Db.exec db close_sql ((outcome :> Review_state_kind.t), by.name, at, rid)
