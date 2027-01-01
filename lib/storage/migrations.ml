(* The schema's history. Never edit a migration once it is applied anywhere
   but your own database; add a new one. Timestamps are RFC 3339 in UTC with
   a fixed number of digits, so ordering them as text orders them in time;
   rows with the same time keep the order they were written in. *)

(* The oldest SQLite that runs every migration: 3.53.0 added [ALTER COLUMN ...
   SET NOT NULL]. *)
let sqlite_needed = "3.53.0"

let all : Database.Migrator.migration list =
  [
    {
      version = 1;
      name = "initial";
      up =
        {|
CREATE TABLE reviews (
  id INTEGER PRIMARY KEY,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  author TEXT NOT NULL,
  branch TEXT NOT NULL,
  base TEXT NOT NULL,
  state TEXT NOT NULL,
  created_at TEXT NOT NULL) STRICT;
CREATE UNIQUE INDEX one_live_review_per_branch
  ON reviews (branch) WHERE state <> 'closed';
CREATE INDEX reviews_by_time ON reviews (created_at);
CREATE INDEX reviews_by_state ON reviews (state, created_at);

CREATE TABLE revisions (
  review INTEGER NOT NULL REFERENCES reviews (id),
  n INTEGER NOT NULL,
  base TEXT NOT NULL,
  head TEXT NOT NULL,
  seen_at TEXT NOT NULL,
  PRIMARY KEY (review, n)) STRICT, WITHOUT ROWID;
CREATE INDEX revisions_by_time ON revisions (review, seen_at);

CREATE TABLE batches (
  review INTEGER NOT NULL REFERENCES reviews (id),
  n INTEGER NOT NULL,
  author TEXT NOT NULL,
  verdict TEXT NOT NULL,
  body TEXT,
  revision INTEGER NOT NULL,
  submitted_at TEXT NOT NULL,
  PRIMARY KEY (review, n),
  FOREIGN KEY (review, revision) REFERENCES revisions (review, n)) STRICT, WITHOUT ROWID;
CREATE INDEX batches_by_time ON batches (review, submitted_at);

CREATE TABLE threads (
  review INTEGER NOT NULL REFERENCES reviews (id),
  n INTEGER NOT NULL,
  revision INTEGER NOT NULL,
  path TEXT NOT NULL,
  side TEXT NOT NULL,
  first_line INTEGER NOT NULL,
  last_line INTEGER NOT NULL,
  quoted TEXT NOT NULL,
  created_by TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (review, n),
  FOREIGN KEY (review, revision) REFERENCES revisions (review, n)) STRICT, WITHOUT ROWID;
CREATE INDEX threads_by_time ON threads (review, created_at);

CREATE TABLE comments (
  id INTEGER PRIMARY KEY,
  review INTEGER NOT NULL,
  thread INTEGER NOT NULL,
  author TEXT NOT NULL,
  body TEXT NOT NULL,
  suggestion TEXT,
  batch INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  FOREIGN KEY (review, thread) REFERENCES threads (review, n),
  FOREIGN KEY (review, batch) REFERENCES batches (review, n)) STRICT;
CREATE INDEX comments_by_time ON comments (review, created_at);
CREATE INDEX comments_by_thread ON comments (review, thread);
CREATE INDEX comments_by_batch ON comments (review, batch);

CREATE TABLE state_changes (
  id INTEGER PRIMARY KEY,
  review INTEGER NOT NULL,
  thread INTEGER NOT NULL,
  author TEXT NOT NULL,
  state TEXT NOT NULL,
  revision INTEGER NOT NULL,
  batch INTEGER NOT NULL,
  changed_at TEXT NOT NULL,
  FOREIGN KEY (review, thread) REFERENCES threads (review, n),
  FOREIGN KEY (review, batch) REFERENCES batches (review, n)) STRICT;
CREATE INDEX state_changes_by_time ON state_changes (review, changed_at);
CREATE INDEX state_changes_by_thread ON state_changes (review, thread, changed_at);
CREATE INDEX state_changes_by_batch ON state_changes (review, batch);

CREATE TABLE draft_entries (
  id INTEGER PRIMARY KEY,
  review INTEGER NOT NULL REFERENCES reviews (id),
  author TEXT NOT NULL,
  revision INTEGER NOT NULL,
  drafted_at TEXT NOT NULL,
  kind TEXT NOT NULL,
  thread INTEGER,
  path TEXT,
  side TEXT,
  first_line INTEGER,
  last_line INTEGER,
  quoted TEXT,
  state TEXT,
  body TEXT,
  suggestion TEXT) STRICT;
CREATE INDEX draft_entries_by_author ON draft_entries (review, author, drafted_at);

CREATE TABLE events (
  seq INTEGER PRIMARY KEY,
  review INTEGER NOT NULL REFERENCES reviews (id),
  kind TEXT NOT NULL,
  revision INTEGER,
  batch INTEGER,
  author TEXT NOT NULL,
  occurred_at TEXT NOT NULL) STRICT;
CREATE INDEX events_by_review ON events (review);

CREATE TABLE cursors (
  review INTEGER NOT NULL REFERENCES reviews (id),
  author TEXT NOT NULL,
  seq INTEGER NOT NULL,
  PRIMARY KEY (review, author)) STRICT, WITHOUT ROWID;
|};
      down =
        {|
DROP TABLE cursors;
DROP TABLE events;
DROP TABLE draft_entries;
DROP TABLE state_changes;
DROP TABLE comments;
DROP TABLE threads;
DROP TABLE batches;
DROP TABLE revisions;
DROP TABLE reviews;
|};
    };
    {
      version = 2;
      name = "authors";
      up =
        {|
CREATE TABLE authors (
  name TEXT PRIMARY KEY,
  kind TEXT NOT NULL) STRICT, WITHOUT ROWID;
INSERT INTO authors (name, kind)
  SELECT DISTINCT author, 'person' FROM (
    SELECT author FROM reviews
    UNION SELECT author FROM batches
    UNION SELECT created_by FROM threads
    UNION SELECT author FROM comments
    UNION SELECT author FROM state_changes
    UNION SELECT author FROM draft_entries);
|};
      down = {|
DROP TABLE authors;
|};
    };
    {
      version = 3;
      name = "viewed files";
      up =
        {|
CREATE TABLE viewed_files (
  review INTEGER NOT NULL REFERENCES reviews (id),
  viewer TEXT NOT NULL,
  path TEXT NOT NULL,
  old_blob TEXT,
  new_blob TEXT,
  viewed_at TEXT NOT NULL,
  PRIMARY KEY (review, viewer, path)) STRICT, WITHOUT ROWID;
CREATE INDEX viewed_files_by_time ON viewed_files (review, viewer, viewed_at);
|};
      down = {|
DROP TABLE viewed_files;
|};
    };
    (* A review closed before this has a closed event, written in the same
       transaction as its state, which says who closed it and when. *)
    {
      version = 4;
      name = "who closed";
      up =
        {|
ALTER TABLE reviews ADD COLUMN closed_by TEXT;
ALTER TABLE reviews ADD COLUMN closed_at TEXT;
UPDATE reviews SET (closed_by, closed_at) = (
  SELECT author, occurred_at FROM events
  WHERE events.review = reviews.id AND events.kind = 'closed'
  ORDER BY seq LIMIT 1)
WHERE state = 'closed';
|};
      down =
        {|
ALTER TABLE reviews DROP COLUMN closed_at;
ALTER TABLE reviews DROP COLUMN closed_by;
|};
    };
    (* SQLite renames what foreign keys refer to with the table and columns, but
       not an index named after them. *)
    {
      version = 5;
      name = "patchsets";
      up =
        {|
ALTER TABLE revisions RENAME TO patchsets;
DROP INDEX revisions_by_time;
CREATE INDEX patchsets_by_time ON patchsets (review, seen_at);
ALTER TABLE batches RENAME COLUMN revision TO patchset;
ALTER TABLE threads RENAME COLUMN revision TO patchset;
ALTER TABLE state_changes RENAME COLUMN revision TO patchset;
ALTER TABLE draft_entries RENAME COLUMN revision TO patchset;
ALTER TABLE events RENAME COLUMN revision TO patchset;
UPDATE events SET kind = 'patchset' WHERE kind = 'revision';
|};
      down =
        {|
UPDATE events SET kind = 'revision' WHERE kind = 'patchset';
ALTER TABLE events RENAME COLUMN patchset TO revision;
ALTER TABLE draft_entries RENAME COLUMN patchset TO revision;
ALTER TABLE state_changes RENAME COLUMN patchset TO revision;
ALTER TABLE threads RENAME COLUMN patchset TO revision;
ALTER TABLE batches RENAME COLUMN patchset TO revision;
DROP INDEX patchsets_by_time;
ALTER TABLE patchsets RENAME TO revisions;
CREATE INDEX revisions_by_time ON revisions (review, seen_at);
|};
    };
    (* Every patchset, batch and closing has an event, and a trigger updates the
       review with it. *)
    {
      version = 6;
      name = "review updates";
      up =
        {|
ALTER TABLE reviews ADD COLUMN updated_at TEXT;
UPDATE reviews SET updated_at = coalesce(
  (SELECT max(occurred_at) FROM events WHERE events.review = reviews.id),
  created_at);
CREATE INDEX reviews_by_update ON reviews (updated_at);
CREATE INDEX reviews_by_state_and_update ON reviews (state, updated_at);
CREATE TRIGGER update_review AFTER INSERT ON events
BEGIN
  UPDATE reviews SET updated_at = NEW.occurred_at WHERE id = NEW.review;
END;
|};
      down =
        {|
DROP TRIGGER update_review;
DROP INDEX reviews_by_state_and_update;
DROP INDEX reviews_by_update;
ALTER TABLE reviews DROP COLUMN updated_at;
|};
    };
    (* Triggers keep the counts, so that nothing can change a review's state
       without them. A state no review has been in has no row. *)
    {
      version = 7;
      name = "review counts";
      up =
        {|
CREATE TABLE review_counts (
  state TEXT PRIMARY KEY,
  reviews INTEGER NOT NULL) STRICT, WITHOUT ROWID;
INSERT INTO review_counts (state, reviews)
  SELECT state, count(*) FROM reviews GROUP BY state;
CREATE TRIGGER count_new_review AFTER INSERT ON reviews
BEGIN
  INSERT INTO review_counts (state, reviews) VALUES (NEW.state, 1)
    ON CONFLICT (state) DO UPDATE SET reviews = reviews + 1;
END;
CREATE TRIGGER count_changed_review AFTER UPDATE OF state ON reviews
WHEN OLD.state <> NEW.state
BEGIN
  UPDATE review_counts SET reviews = reviews - 1 WHERE state = OLD.state;
  INSERT INTO review_counts (state, reviews) VALUES (NEW.state, 1)
    ON CONFLICT (state) DO UPDATE SET reviews = reviews + 1;
END;
|};
      down =
        {|
DROP TRIGGER count_changed_review;
DROP TRIGGER count_new_review;
DROP TABLE review_counts;
|};
    };
    (* A batch's comment on the review moves to the table of its own. Going down,
       a cursor can't stay past the last event, as the next event would take a
       number it has passed. *)
    {
      version = 8;
      name = "review comments";
      up =
        {|
CREATE TABLE review_comments (
  review INTEGER NOT NULL REFERENCES reviews (id),
  n INTEGER NOT NULL,
  author TEXT NOT NULL,
  body TEXT NOT NULL,
  batch INTEGER,
  created_at TEXT NOT NULL,
  PRIMARY KEY (review, n),
  FOREIGN KEY (review, batch) REFERENCES batches (review, n)) STRICT, WITHOUT ROWID;
CREATE INDEX review_comments_by_time ON review_comments (review, created_at);
CREATE UNIQUE INDEX review_comments_by_batch ON review_comments (review, batch);
INSERT INTO review_comments (review, n, author, body, batch, created_at)
  SELECT
    review,
    row_number() OVER (PARTITION BY review ORDER BY submitted_at, n),
    author,
    body,
    n,
    submitted_at
  FROM batches
  WHERE body IS NOT NULL;
ALTER TABLE batches DROP COLUMN body;
ALTER TABLE events ADD COLUMN review_comment INTEGER;
|};
      down =
        {|
ALTER TABLE batches ADD COLUMN body TEXT;
UPDATE batches SET body = (
  SELECT body FROM review_comments
  WHERE review_comments.review = batches.review
    AND review_comments.batch = batches.n);
DELETE FROM events WHERE kind = 'review_comment';
UPDATE cursors SET seq = min(seq, (SELECT coalesce(max(seq), 0) FROM events));
ALTER TABLE events DROP COLUMN review_comment;
DROP TABLE review_comments;
|};
    };
    (* A review is updated when it is made, so it always has a time. *)
    {
      version = 9;
      name = "review updated at not null";
      up =
        {|
UPDATE reviews SET updated_at = created_at WHERE updated_at IS NULL;
ALTER TABLE reviews ALTER COLUMN updated_at SET NOT NULL;
|};
      down = {|
ALTER TABLE reviews ALTER COLUMN updated_at DROP NOT NULL;
|};
    };
    (* Each patchset keeps the base branch it was compared with, so a change of
       base shows between two patchsets. Patchsets before this take their
       review's base branch now, which a review moved to the default base by
       itself didn't always have. *)
    {
      version = 10;
      name = "patchset base branches";
      up =
        {|
ALTER TABLE patchsets ADD COLUMN base_branch TEXT;
UPDATE patchsets SET base_branch = (
  SELECT review.base FROM reviews AS review
  WHERE review.id = patchsets.review);
ALTER TABLE patchsets ALTER COLUMN base_branch SET NOT NULL;
|};
      down = {|
ALTER TABLE patchsets DROP COLUMN base_branch;
|};
    };
    (* As version 5 renamed revisions to patchsets. *)
    {
      version = 11;
      name = "snapshots";
      up =
        {|
ALTER TABLE patchsets RENAME TO snapshots;
DROP INDEX patchsets_by_time;
CREATE INDEX snapshots_by_time ON snapshots (review, seen_at);
ALTER TABLE batches RENAME COLUMN patchset TO snapshot;
ALTER TABLE threads RENAME COLUMN patchset TO snapshot;
ALTER TABLE state_changes RENAME COLUMN patchset TO snapshot;
ALTER TABLE draft_entries RENAME COLUMN patchset TO snapshot;
ALTER TABLE events RENAME COLUMN patchset TO snapshot;
UPDATE events SET kind = 'snapshot' WHERE kind = 'patchset';
|};
      down =
        {|
UPDATE events SET kind = 'patchset' WHERE kind = 'snapshot';
ALTER TABLE events RENAME COLUMN snapshot TO patchset;
ALTER TABLE draft_entries RENAME COLUMN snapshot TO patchset;
ALTER TABLE state_changes RENAME COLUMN snapshot TO patchset;
ALTER TABLE threads RENAME COLUMN snapshot TO patchset;
ALTER TABLE batches RENAME COLUMN snapshot TO patchset;
DROP INDEX snapshots_by_time;
ALTER TABLE snapshots RENAME TO patchsets;
CREATE INDEX patchsets_by_time ON patchsets (review, seen_at);
|};
    };
    (* A batch that only comments has no verdict, and closing a review keeps its
       verdicts. Nothing says how reviews closed before this ended: one whose
       latest verdict approved it is taken to be merged, and any other
       cancelled. *)
    {
      version = 12;
      name = "review outcomes";
      up =
        {|
ALTER TABLE batches ALTER COLUMN verdict DROP NOT NULL;
UPDATE batches SET verdict = NULL WHERE verdict = 'comment';
DROP INDEX one_live_review_per_branch;
UPDATE reviews SET state = CASE
  WHEN state <> 'closed' THEN 'open'
  WHEN 'approve' = (
    SELECT verdict FROM batches
    WHERE batches.review = reviews.id AND verdict IS NOT NULL
    ORDER BY n DESC LIMIT 1) THEN 'merged'
  ELSE 'cancelled' END;
DELETE FROM review_counts WHERE state IN ('approved', 'closed');
CREATE UNIQUE INDEX one_open_review_per_branch
  ON reviews (branch) WHERE state = 'open';
|};
      down =
        {|
DROP INDEX one_open_review_per_branch;
UPDATE reviews SET state = CASE
  WHEN state <> 'open' THEN 'closed'
  WHEN 'approve' = (
    SELECT verdict FROM batches
    WHERE batches.review = reviews.id AND verdict IS NOT NULL
    ORDER BY n DESC LIMIT 1) THEN 'approved'
  ELSE 'open' END;
DELETE FROM review_counts WHERE state IN ('merged', 'cancelled');
CREATE UNIQUE INDEX one_live_review_per_branch
  ON reviews (branch) WHERE state <> 'closed';
UPDATE batches SET verdict = 'comment' WHERE verdict IS NULL;
ALTER TABLE batches ALTER COLUMN verdict SET NOT NULL;
|};
    };
  ]
