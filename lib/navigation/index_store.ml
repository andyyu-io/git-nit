open Model
open Types
open Database

type t = Db.t

let path ~common_dir = Path.(common_dir / "git-nit-index.db")

let open_ ~sw ~stdenv path =
  let db = Db.open_ ~sw ~stdenv path in
  Index_schema.ensure db;
  db

let close = Db.close

let with_open (stdenv : Eio_unix.Stdenv.base) repo f =
  Eio.Switch.run @@ fun sw ->
  let store =
    open_ ~sw
      ~stdenv:(stdenv :> Caqti_eio.stdenv)
      (path ~common_dir:(Git.common_dir repo))
  in
  Fun.protect ~finally:(fun () -> close store) (fun () -> f store)

let symbol_id = Ty.id Symbol_id.of_int Symbol_id.to_int
let role = Ty.named "symbol role" Symbol_role.of_string Symbol_role.to_string

let relation =
  Ty.named "symbol relation" Symbol_relation.of_string Symbol_relation.to_string

let delete_sql =
  Db.Sql.v
    Ty.(oid -->. unit)
    {|
      DELETE FROM code_indexes
      WHERE commit_oid = ?
    |}

let insert_index_sql =
  Db.Sql.v
    Ty.(t2 oid time -->! int)
    {|
      INSERT INTO code_indexes (commit_oid, created_at)
      VALUES (?, ?)
      RETURNING id
    |}

let insert_document_sql =
  Db.Sql.v
    Ty.(t3 int path (option string) -->! int)
    {|
      INSERT INTO documents (code_index, path, error)
      VALUES (?, ?, ?)
      RETURNING id
    |}

let insert_symbol_sql =
  Db.Sql.v
    Ty.(t2 int string -->! symbol_id)
    {|
      INSERT INTO symbols (code_index, name)
      VALUES (?, ?)
      RETURNING id
    |}

let insert_occurrence_sql =
  Db.Sql.v
    Ty.(t6 int line col col symbol_id role -->. unit)
    {|
      INSERT INTO occurrences (
        document,
        line,
        start_character,
        end_character,
        symbol,
        role
      )
      VALUES (?, ?, ?, ?, ?, ?)
    |}

(* Two indexers' documents may give a pair of global symbols one relationship. *)
let insert_relationship_sql =
  Db.Sql.v
    Ty.(t3 symbol_id relation symbol_id -->. unit)
    {|
      INSERT INTO relationships (symbol, relation, other)
      VALUES (?, ?, ?)
      ON CONFLICT DO NOTHING
    |}

(* A symbol's signature, as its language and text, and its documentation. *)
let symbol_docs =
  Ty.(
    product (fun language text documentation : (symbol_docs, _) result ->
        match (language, text) with
        | Some language, Some text ->
            Ok { signature = Some { language; text }; documentation }
        | None, None -> Ok { signature = None; documentation }
        | Some _, None | None, Some _ ->
            Error "a signature without its language or its text")
    @@ proj (option string) (fun (d : symbol_docs) ->
        Option.map (fun (s : signature) -> s.language) d.signature)
    @@ proj (option string) (fun (d : symbol_docs) ->
        Option.map (fun (s : signature) -> s.text) d.signature)
    @@ proj (option string) (fun (d : symbol_docs) -> d.documentation)
    @@ proj_end)

(* Two documents may describe one global symbol: the first is kept. *)
let insert_docs_sql =
  Db.Sql.v
    Ty.(t2 symbol_id symbol_docs -->. unit)
    {|
      INSERT INTO symbol_docs (
        symbol,
        signature_language,
        signature,
        documentation
      )
      VALUES (?, ?, ?, ?)
      ON CONFLICT DO NOTHING
    |}

(* What gives a name's id, inserting its symbol the first time. *)
let symbol_ids db index =
  Fun.memo (module String) @@ fun name ->
  Db.find db insert_symbol_sql (index, name)

let insert_document db index global
    ({ path; occurrences; relationships; descriptions; error } : Scip.document)
    =
  let document = Db.find db insert_document_sql (index, path, error) in
  let local = symbol_ids db index in
  let id : Scip.symbol -> Symbol_id.t = function
    | Global name -> global name
    | Local name -> local name
  in
  occurrences
  |> List.iter (fun (o : Scip.occurrence) ->
      Db.exec db insert_occurrence_sql
        ( document,
          o.line,
          o.start_character,
          o.end_character,
          id o.symbol,
          o.role ));
  relationships
  |> List.iter (fun ({ symbol; relation; other } : Scip.relationship) ->
      Db.exec db insert_relationship_sql (id symbol, relation, id other));
  descriptions
  |> List.iter @@ fun ({ symbol; docs } : Scip.description) ->
     Db.exec db insert_docs_sql (id symbol, docs)

let replace t commit documents =
  Db.write t @@ fun db ->
  Db.exec db delete_sql commit;
  let index = Db.find db insert_index_sql (commit, Time.now ()) in
  List.iter (insert_document db index (symbol_ids db index)) documents

let commits_sql =
  Db.Sql.v
    Ty.(unit -->* oid)
    {|
      SELECT commit_oid
      FROM code_indexes
      ORDER BY commit_oid
    |}

let commits t = Db.read t @@ fun db -> Db.collect db commits_sql ()

let delete t commits =
  commits
  |> List.iter (fun commit ->
      Db.write t @@ fun db -> Db.exec db delete_sql commit);
  Db.shrink t

type tx = Db.tx
type index = { id : int; created_at : Time.t }

let read = Db.read
let created_at index = index.created_at

let index =
  Ty.(
    product (fun id created_at -> Ok { id; created_at })
    @@ proj int (fun index -> index.id)
    @@ proj time (fun index -> index.created_at)
    @@ proj_end)

let find_sql =
  Db.Sql.v
    Ty.(oid -->? index)
    {|
      SELECT id, created_at
      FROM code_indexes
      WHERE commit_oid = ?
    |}

let find db commit = Db.find_opt db find_sql commit

let has_file_sql =
  Db.Sql.v
    Ty.(t2 int path -->? int)
    {|
      SELECT id
      FROM documents
      WHERE code_index = ?
        AND path = ?
      LIMIT 1
    |}

let has_file db (index : index) ~path =
  Db.find_opt db has_file_sql (index.id, path) |> Option.is_some

let file_count_sql =
  Db.Sql.v
    Ty.(int -->! int)
    {|
      SELECT count(DISTINCT path)
      FROM documents
      WHERE code_index = ?
    |}

let file_error =
  Ty.(
    product (fun path message -> Ok ({ path; message } : file_error))
    @@ proj path (fun (e : file_error) -> e.path)
    @@ proj string (fun (e : file_error) -> e.message)
    @@ proj_end)

let errors_sql =
  Db.Sql.v
    Ty.(int -->* file_error)
    {|
      SELECT path, error
      FROM documents
      WHERE code_index = ?
        AND error IS NOT NULL
      ORDER BY path, id
    |}

let errors db (index : index) =
  match Db.collect db errors_sql index.id with
  | [] -> None
  | first :: _ as errors ->
      let files_with_errors =
        errors
        |> List.map (fun (e : file_error) -> e.path)
        |> List.sort_uniq Path.compare
        |> List.length
      in
      let files = Db.find db file_count_sql index.id in
      Some { files; files_with_errors; first }

type found = { id : Symbol_id.t; at : code_range }

(* An occurrence's columns: its line, then where it starts and ends there. *)
let range =
  Ty.(
    product (fun line start_character end_character : (code_range, _) result ->
        Ok
          {
            start = { line; character = start_character };
            end_ = { line; character = end_character };
          })
    @@ proj line (fun (r : code_range) -> r.start.line)
    @@ proj col (fun (r : code_range) -> r.start.character)
    @@ proj col (fun (r : code_range) -> r.end_.character)
    @@ proj_end)

let found =
  Ty.(
    product (fun id at -> Ok { id; at })
    @@ proj symbol_id (fun (f : found) -> f.id)
    @@ proj range (fun f -> f.at)
    @@ proj_end)

let covering_sql =
  Db.Sql.v
    Ty.(t5 int path line col col -->* found)
    {|
      SELECT symbol, line, start_character, end_character
      FROM documents
      JOIN occurrences ON occurrences.document = documents.id
      WHERE code_index = ?
        AND path = ?
        AND line = ?
        AND start_character <= ?
        AND end_character > ?
      ORDER BY documents.id, start_character, end_character, symbol
    |}

let covering db (index : index) ~path ({ line; character } : code_position) =
  Db.collect db covering_sql (index.id, path, line, character, character)

let all_sql =
  Db.Sql.v
    Ty.(t2 int path -->* found)
    {|
      SELECT symbol, line, start_character, end_character
      FROM documents
      JOIN occurrences ON occurrences.document = documents.id
      WHERE code_index = ?
        AND path = ?
        AND start_character < end_character
      ORDER BY documents.id, line, start_character, end_character, symbol
    |}

let all db (index : index) ~path = Db.collect db all_sql (index.id, path)

let location =
  Ty.(
    product (fun path range -> Ok ({ path; range } : location))
    @@ proj path (fun (l : location) -> l.path)
    @@ proj range (fun (l : location) -> l.range)
    @@ proj_end)

let locations_sql =
  Db.Sql.v
    Ty.(t2 symbol_id role -->* location)
    {|
      SELECT path, line, start_character, end_character
      FROM occurrences
      JOIN documents ON documents.id = occurrences.document
      WHERE symbol = ?
        AND role = ?
      ORDER BY
        occurrences.document,
        line,
        start_character,
        end_character
    |}

let locations db symbol role = Db.collect db locations_sql (symbol, role)

let docs_sql =
  Db.Sql.v
    Ty.(symbol_id -->? symbol_docs)
    {|
      SELECT signature_language, signature, documentation
      FROM symbol_docs
      WHERE symbol = ?
    |}

let docs db symbol = Db.find_opt db docs_sql symbol

let used_by_sql =
  Db.Sql.v
    Ty.(t4 int path role role -->* path)
    {|
      SELECT used.path
      FROM documents AS users
      JOIN occurrences AS uses ON uses.document = users.id
      JOIN occurrences AS sources ON sources.symbol = uses.symbol
      JOIN documents AS used ON used.id = sources.document
      WHERE users.code_index = ?
        AND users.path = ?
        AND uses.role = ?
        AND sources.role = ?
        AND used.path <> users.path
    |}

let used_by db (index : index) ~path =
  let sources role =
    Db.collect db used_by_sql (index.id, path, Symbol_role.Reference, role)
  in
  sources Definition @ sources Declaration |> List.sort_uniq Path.compare

let others_sql =
  Db.Sql.v
    Ty.(t2 symbol_id relation -->* symbol_id)
    {|
      SELECT other
      FROM relationships
      WHERE symbol = ?
        AND relation = ?
      ORDER BY other
    |}

let others db symbol relation = Db.collect db others_sql (symbol, relation)

let related_to_sql =
  Db.Sql.v
    Ty.(t2 symbol_id relation -->* symbol_id)
    {|
      SELECT symbol
      FROM relationships
      WHERE other = ?
        AND relation = ?
      ORDER BY symbol
    |}

let related_to db other relation = Db.collect db related_to_sql (other, relation)
