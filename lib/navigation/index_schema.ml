open Database

module Log =
  (val Logging.source "git-nit.index-schema" ~doc:"The code indexes' schema")

(* Edit it in place: the indexes can be made again, so they have no
   migrations. *)
let sql =
  {|
CREATE TABLE code_indexes (
  id INTEGER PRIMARY KEY,
  commit_oid TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL
) STRICT;

CREATE TABLE documents (
  id INTEGER PRIMARY KEY,
  code_index INTEGER NOT NULL REFERENCES code_indexes (id) ON DELETE CASCADE,
  path TEXT NOT NULL,
  error TEXT
) STRICT;

CREATE INDEX documents_by_path ON documents (code_index, path);

CREATE TABLE symbols (
  id INTEGER PRIMARY KEY,
  code_index INTEGER NOT NULL REFERENCES code_indexes (id) ON DELETE CASCADE,
  name TEXT NOT NULL
) STRICT;

CREATE INDEX symbols_by_index ON symbols (code_index);

CREATE TABLE symbol_docs (
  symbol INTEGER PRIMARY KEY REFERENCES symbols (id) ON DELETE CASCADE,
  signature_language TEXT,
  signature TEXT,
  documentation TEXT
) STRICT;

-- Lines and characters count from 1.
CREATE TABLE occurrences (
  document INTEGER NOT NULL REFERENCES documents (id) ON DELETE CASCADE,
  line INTEGER NOT NULL,
  start_character INTEGER NOT NULL,
  end_character INTEGER NOT NULL,
  symbol INTEGER NOT NULL REFERENCES symbols (id) ON DELETE CASCADE,
  role TEXT NOT NULL,
  PRIMARY KEY (document, line, start_character, end_character, symbol, role)
) STRICT, WITHOUT ROWID;

CREATE INDEX occurrences_by_symbol ON occurrences (symbol, role);

CREATE TABLE relationships (
  symbol INTEGER NOT NULL REFERENCES symbols (id) ON DELETE CASCADE,
  relation TEXT NOT NULL,
  other INTEGER NOT NULL REFERENCES symbols (id) ON DELETE CASCADE,
  PRIMARY KEY (symbol, relation, other)
) STRICT, WITHOUT ROWID;

CREATE INDEX relationships_by_other ON relationships (other, relation);
|}

(* Which schema a database has: part of the SQL's hash, kept as SQLite's
   [user_version]. *)
let version = Int32.to_int (String.get_int32_be (Digest.BLAKE256.string sql) 0)
let is_current tx = Int.equal (Db.user_version tx) version

(* Latest first, so a table goes before those it refers to. *)
let tables_sql =
  Db.Sql.v
    Ty.(unit -->* string)
    {|
      SELECT name
      FROM sqlite_schema
      WHERE type = 'table'
        AND name NOT LIKE 'sqlite_%'
      ORDER BY rowid DESC
    |}

let drop_table tx name =
  Db.exec_script tx (Format.asprintf {|DROP TABLE "%s"|} name)

let rebuild tx =
  Db.collect tx tables_sql () |> List.iter (drop_table tx);
  Db.exec_script tx sql;
  Db.set_user_version tx version;
  Log.info (fun m -> m "made the code indexes' database afresh" [])

let ensure db =
  if not (Db.read db is_current) then
    Db.write db (fun tx -> if not (is_current tx) then rebuild tx)
