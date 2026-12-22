open Model
open Types

type symbol = Global of string | Local of string
type occurrence = { range : code_range; symbol : symbol; role : Symbol_role.t }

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

type t = Database.t

let path ~common_dir = Filename.concat common_dir "git-nit-index.db"

let open_ ~sw ~stdenv file last =
  Database.open_ ~sw ~stdenv file last Index_migrations.all

let close = Database.close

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
  Database.write t (fun db ->
      Db.exec db delete_sql commit;
      let index = Db.find db insert_index_sql (commit, Time.now ()) in
      List.iter (insert_document db index (Hashtbl.create 1024)) documents)

type tx = Db.t
type index = int
type symbol_id = int

let read = Database.read

let find_sql =
  Db.Sql.v Ty.(oid -->? int) "SELECT id FROM code_indexes WHERE commit_oid = ?"

let find db commit = Db.find_opt db find_sql commit

type found = { id : symbol_id; at : code_range }

let range =
  Ty.(
    product (fun start end_ -> Ok ({ start; end_ } : code_range))
    @@ proj position (fun (r : code_range) -> r.start)
    @@ proj position (fun (r : code_range) -> r.end_)
    @@ proj_end)

let found =
  Ty.(
    product (fun id at -> Ok { id; at })
    @@ proj int (fun f -> f.id)
    @@ proj range (fun f -> f.at)
    @@ proj_end)

let covering_sql =
  Db.Sql.v
    Ty.(t4 int string position position -->* found)
    "SELECT symbol, start_line, start_character, end_line, end_character FROM \
     documents JOIN occurrences ON occurrences.document = documents.id WHERE \
     code_index = ? AND path = ? AND (start_line, start_character) <= (?, ?) \
     AND (end_line, end_character) > (?, ?) ORDER BY documents.id, start_line, \
     start_character, end_line, end_character, symbol"

let covering db index ~path position =
  Db.collect db covering_sql (index, path, position, position)

let ranges_sql =
  Db.Sql.v
    Ty.(t2 int string -->* range)
    "SELECT start_line, start_character, end_line, end_character FROM \
     documents JOIN occurrences ON occurrences.document = documents.id WHERE \
     code_index = ? AND path = ? AND (start_line, start_character) < \
     (end_line, end_character) ORDER BY documents.id, start_line, \
     start_character, end_line, end_character"

let ranges db index ~path = Db.collect db ranges_sql (index, path)

let location =
  Ty.(
    product (fun path range -> Ok ({ path; range } : location))
    @@ proj string (fun (l : location) -> l.path)
    @@ proj range (fun (l : location) -> l.range)
    @@ proj_end)

let locations_sql =
  Db.Sql.v
    Ty.(t2 int role -->* location)
    "SELECT path, start_line, start_character, end_line, end_character FROM \
     occurrences JOIN documents ON documents.id = occurrences.document WHERE \
     symbol = ? AND role = ? ORDER BY occurrences.document, start_line, \
     start_character, end_line, end_character"

let locations db symbol role = Db.collect db locations_sql (symbol, role)

let others_sql =
  Db.Sql.v
    Ty.(t2 int relation -->* int)
    "SELECT other FROM relationships WHERE symbol = ? AND relation = ? ORDER \
     BY other"

let others db symbol relation = Db.collect db others_sql (symbol, relation)

let related_to_sql =
  Db.Sql.v
    Ty.(t2 int relation -->* int)
    "SELECT symbol FROM relationships WHERE other = ? AND relation = ? ORDER \
     BY symbol"

let related_to db other relation = Db.collect db related_to_sql (other, relation)
