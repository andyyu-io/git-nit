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
        id title body author branch base kind closed created_at pull_request ->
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
