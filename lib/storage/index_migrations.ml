(* The schema of the code indexes' database. As with {!Migrations}, never edit
   one that is applied anywhere but your own. *)

let all : Migrator.migration list =
  [
    {
      version = 1;
      name = "code indexes";
      up =
        {|
CREATE TABLE code_indexes (
  id INTEGER PRIMARY KEY,
  commit_oid TEXT NOT NULL UNIQUE,
  created_at TEXT NOT NULL) STRICT;
CREATE TABLE documents (
  id INTEGER PRIMARY KEY,
  code_index INTEGER NOT NULL REFERENCES code_indexes (id) ON DELETE CASCADE,
  path TEXT NOT NULL) STRICT;
CREATE INDEX documents_by_path ON documents (code_index, path);
CREATE TABLE symbols (
  id INTEGER PRIMARY KEY,
  code_index INTEGER NOT NULL REFERENCES code_indexes (id) ON DELETE CASCADE,
  name TEXT NOT NULL) STRICT;
CREATE INDEX symbols_by_index ON symbols (code_index);
CREATE TABLE occurrences (
  document INTEGER NOT NULL REFERENCES documents (id) ON DELETE CASCADE,
  start_line INTEGER NOT NULL,
  start_character INTEGER NOT NULL,
  end_line INTEGER NOT NULL,
  end_character INTEGER NOT NULL,
  symbol INTEGER NOT NULL REFERENCES symbols (id) ON DELETE CASCADE,
  role TEXT NOT NULL,
  PRIMARY KEY (document, start_line, start_character, end_line, end_character,
    symbol, role)) STRICT, WITHOUT ROWID;
CREATE INDEX occurrences_by_symbol ON occurrences (symbol, role);
CREATE TABLE relationships (
  symbol INTEGER NOT NULL REFERENCES symbols (id) ON DELETE CASCADE,
  relation TEXT NOT NULL,
  other INTEGER NOT NULL REFERENCES symbols (id) ON DELETE CASCADE,
  PRIMARY KEY (symbol, relation, other)) STRICT, WITHOUT ROWID;
CREATE INDEX relationships_by_other ON relationships (other, relation);
|};
      down =
        {|
DROP TABLE relationships;
DROP TABLE occurrences;
DROP TABLE symbols;
DROP TABLE documents;
DROP TABLE code_indexes;
|};
    };
  ]
