import { For, Show } from "solid-js";
import { A as Link, useNavigate } from "@solidjs/router";
import type * as A from "../api";
import { shortOid } from "../lib/format";
import * as links from "../lib/links";
import { me } from "../lib/me";
import { betweenRange, choices, compared, label, snapshot, type Compared } from "./snapshots";
import { useReview } from "./review-data";
import { useShownRange } from "./shown";

const sameRange = (a: links.Range, b: links.Range) => a.from === b.from && a.to === b.to;

/** What a range is to the review: its snapshots compared, one of its commits, or two commits. */
function describe(r: A.ReviewDetail, commits: A.Commit[], range: links.Range): string {
  const c = compared(r, range);
  if (c) return label(r, c);
  const commit = commits.find((c) => {
    const cr = links.commitRange(c);
    return cr && sameRange(cr, range);
  });
  if (commit) return `commit ${shortOid(commit.oid)}: ${commit.subject}`;
  return `${shortOid(range.from)}..${shortOid(range.to)}`;
}

/** Above the Files tab: what it shows, the snapshot picker, and a link back to the latest snapshot. */
export function SnapshotBar() {
  const range = useShownRange();
  const { review, commits } = useReview();
  const name = () => {
    const g = range();
    return g ? describe(review(), commits.latest ?? [], g) : `the latest snapshot (${review().latest_snapshot})`;
  };
  return (
    <Show when={range() || review().snapshots.length > 1}>
      <div class="range-banner">
        <span class="range-name">
          <Show when={review().snapshots.length > 1}>
            <SnapshotPicker />
          </Show>
          <span>
            Showing <b>{name()}</b>
          </span>
        </span>
        <Show when={range()}>
          <Link href={links.files(review().id)}>Show the latest snapshot</Link>
        </Show>
      </div>
    </Show>
  );
}

/** Chooses what the Files tab shows: the latest snapshot, the changes since an
    older one or the viewer's last review, or between any two snapshots. */
function SnapshotPicker() {
  const range = useShownRange();
  const { review } = useReview();
  const navigate = useNavigate();
  let menu: HTMLDetailsElement | undefined;
  const close = () => menu && (menu.open = false);
  const current = (): Compared | undefined => {
    const g = range();
    return g && compared(review(), g);
  };
  const pair = () => {
    const c = current();
    switch (c?.kind) {
      case "between":
        return { from: c.from.n, to: c.to.n };
      case "own":
      case undefined:
        return { from: review().latest_snapshot - 1, to: review().latest_snapshot };
    }
  };
  const compare = (from: A.SnapshotNo, to: A.SnapshotNo) => {
    const r = review();
    close();
    navigate(links.files(r.id, betweenRange(snapshot(r, from), snapshot(r, Math.max(to, from + 1)))));
  };
  const isShown = (c: { range?: links.Range }) => {
    const g = range();
    return c.range === undefined ? g === undefined : g !== undefined && sameRange(c.range, g);
  };
  return (
    <details class="picker" ref={menu}>
      <summary class="button">Snapshots ▾</summary>
      <div class="picker-menu">
        <For each={choices(review(), me())}>
          {(c) => (
            <Link
              href={links.files(review().id, c.range)}
              class={isShown(c) ? "picker-item picker-shown" : "picker-item"}
              onClick={close}
            >
              {c.label}
            </Link>
          )}
        </For>
        <div class="picker-compare">
          Compare snapshot
          <select
            aria-label="From snapshot"
            value={pair().from}
            onChange={(e) => compare(Number(e.currentTarget.value), pair().to)}
          >
            <For each={review().snapshots.filter((v) => v.n < review().latest_snapshot)}>
              {(v) => <option value={v.n}>{v.n}</option>}
            </For>
          </select>
          to
          <select
            aria-label="To snapshot"
            value={pair().to}
            onChange={(e) => compare(pair().from, Number(e.currentTarget.value))}
          >
            <For each={review().snapshots.filter((v) => v.n > pair().from)}>
              {(v) => <option value={v.n}>{v.n}</option>}
            </For>
          </select>
        </div>
      </div>
    </details>
  );
}
