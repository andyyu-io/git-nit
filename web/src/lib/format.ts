import type * as A from "../api";

const relative = new Intl.RelativeTimeFormat(undefined, { numeric: "auto" });

const units: [Intl.RelativeTimeFormatUnit, number][] = [
  ["year", 365 * 24 * 3600],
  ["month", 30 * 24 * 3600],
  ["day", 24 * 3600],
  ["hour", 3600],
  ["minute", 60],
];

/** How long ago a time was, as "3 hours ago". */
export function ago(time: A.Time, now = Date.now()): string {
  const seconds = (Date.parse(time) - now) / 1000;
  for (const [unit, size] of units) {
    if (Math.abs(seconds) >= size) return relative.format(Math.round(seconds / size), unit);
  }
  return "just now";
}

/** How long something has taken so far, as "1m 10s". */
export function elapsed(since: A.Time, now: number): string {
  const seconds = Math.max(0, Math.floor((now - Date.parse(since)) / 1000));
  const minutes = Math.floor(seconds / 60);
  if (minutes === 0) return `${seconds}s`;
  const hours = Math.floor(minutes / 60);
  return hours === 0 ? `${minutes}m ${seconds % 60}s` : `${hours}h ${minutes % 60}m`;
}

/** A time in full, for tooltips. */
export const fullTime = (time: A.Time) =>
  new Date(time).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" });

/** The calendar day of a time, as "Dec 20, 2026". */
export const day = (time: A.Time) => new Date(time).toLocaleDateString(undefined, { dateStyle: "medium" });

/** What people call a repository, and where it is, from its git common dir: the
    directory `.git` is in, or a bare repository's own, without its `.git` suffix. */
export function repository(r: A.Repository): { name: string; path: string } {
  const path = r.common_dir.replace(/\/\.git$/, "");
  return { name: path.slice(path.lastIndexOf("/") + 1).replace(/\.git$/, ""), path };
}

export const shortOid = (oid: A.Oid) => oid.slice(0, 7);

/** A review's state, without what it carries. */
export const stateKind = (s: A.ReviewState): A.ReviewStateKind => {
  switch (s.kind) {
    case "Open":
      return s;
    case "Closed":
      return s.value.outcome;
  }
};

export function reviewState(s: A.ReviewStateKind): string {
  switch (s.kind) {
    case "Open":
      return "Open";
    case "Merged":
      return "Merged";
    case "Cancelled":
      return "Cancelled";
  }
}

/** A review's latest verdict. */
export function latestVerdict(v: A.Verdict): string {
  switch (v.kind) {
    case "Approve":
      return "Approved";
    case "Request_changes":
      return "Changes requested";
  }
}

/** What someone did by closing a review with an outcome. */
export function outcome(o: A.ReviewOutcome): string {
  switch (o.kind) {
    case "Merged":
      return "marked this as merged";
    case "Cancelled":
      return "cancelled this";
  }
}

export function threadState(s: A.ThreadState): string {
  switch (s.kind) {
    case "Open":
      return "Open";
    case "Addressed":
      return "Addressed";
    case "Resolved":
      return "Resolved";
  }
}

/** What moving a thread to a state is called. */
export function transition(to: A.ThreadState): string {
  switch (to.kind) {
    case "Open":
      return "Reopen";
    case "Addressed":
      return "Mark addressed";
    case "Resolved":
      return "Resolve";
  }
}

/** What someone did by submitting a batch with a verdict, or without one. */
export function verdict(v: A.Verdict | undefined): string {
  switch (v?.kind) {
    case undefined:
      return "commented";
    case "Approve":
      return "approved these changes";
    case "Request_changes":
      return "requested changes";
  }
}

export function statusLabel(s: A.FileStatus): string {
  switch (s.kind) {
    case "Added":
      return "Added";
    case "Deleted":
      return "Deleted";
    case "Modified":
      return "Modified";
    case "Renamed":
      return "Renamed";
    case "Copied":
      return "Copied";
    case "Type_changed":
      return "Type changed";
  }
}
