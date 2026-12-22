open Model
open Types

type position = { line : int; character : int }
type range = { start : position; end_ : position }
type symbol = Global of string | Local of string
type occurrence = { range : range; symbol : symbol; role : Symbol_role.t }

type relationship = {
  symbol : symbol;
  relation : Symbol_relation.t;
  other : symbol;
}

type document = {
  path : string;
  occurrences : occurrence list;
  relationships : relationship list;
}

type t = Db.t

let path ~common_dir = Filename.concat common_dir "git-nit-index.db"

let open_ ~sw ~stdenv file last =
  let db = Db.open_ ~sw ~stdenv file in
  let target = List.length Index_migrations.all in
  match Migrator.run db last ~target Index_migrations.all with
  | Ok () -> db
  | Error problems ->
      Db.close db;
      Error.fail (Schema_mismatch problems)

let close = Db.close

let position =
  Ty.(
    product (fun line character -> Ok { line; character })
    @@ proj int (fun p -> p.line)
    @@ proj int (fun p -> p.character)
    @@ proj_end)

let role = Ty.named "symbol role" Symbol_role.of_string Symbol_role.to_string

let relation =
  Ty.named "symbol relation" Symbol_relation.of_string Symbol_relation.to_string

let delete_sql =
  Db.Sql.v Ty.(oid -->. unit) "DELETE FROM code_indexes WHERE commit_oid = ?"

let insert_index_sql =
  Db.Sql.v
    Ty.(t2 oid time -->! int)
    "INSERT INTO code_indexes (commit_oid, created_at) VALUES (?, ?) RETURNING \
     id"

let insert_document_sql =
  Db.Sql.v
    Ty.(t2 int string -->! int)
    "INSERT INTO documents (code_index, path) VALUES (?, ?) RETURNING id"

let insert_symbol_sql =
  Db.Sql.v
    Ty.(t2 int string -->! int)
    "INSERT INTO symbols (code_index, name) VALUES (?, ?) RETURNING id"

let insert_occurrence_sql =
  Db.Sql.v
    Ty.(t5 int position position int role -->. unit)
    "INSERT INTO occurrences (document, start_line, start_character, end_line, \
     end_character, symbol, role) VALUES (?, ?, ?, ?, ?, ?, ?)"

(* Two indexers' documents may give a pair of global symbols one relationship. *)
let insert_relationship_sql =
  Db.Sql.v
    Ty.(t3 int relation int -->. unit)
    "INSERT INTO relationships (symbol, relation, other) VALUES (?, ?, ?) ON \
     CONFLICT DO NOTHING"

(* The id a name has in [ids], inserting its symbol the first time. *)
let symbol_id db index ids name =
  match Hashtbl.find_opt ids name with
  | Some id -> id
  | None ->
      let id = Db.find db insert_symbol_sql (index, name) in
      Hashtbl.add ids name id;
      id

let insert_document db index globals { path; occurrences; relationships } =
  let document = Db.find db insert_document_sql (index, path) in
  let locals = Hashtbl.create 64 in
  let id = function
    | Global name -> symbol_id db index globals name
    | Local name -> symbol_id db index locals name
  in
  List.iter
    (fun { range = { start; end_ }; symbol; role } ->
      Db.exec db insert_occurrence_sql (document, start, end_, id symbol, role))
    occurrences;
  List.iter
    (fun { symbol; relation; other } ->
      Db.exec db insert_relationship_sql (id symbol, relation, id other))
    relationships

let replace t commit documents =
  Db.write t (fun db ->
      Db.exec db delete_sql commit;
      let index = Db.find db insert_index_sql (commit, Time.now ()) in
      List.iter (insert_document db index (Hashtbl.create 1024)) documents)
