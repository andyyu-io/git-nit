import {
  createContext,
  createMemo,
  createResource,
  For,
  Show,
  useContext,
  type ParentProps,
  type Resource,
} from "solid-js";
import { A as Link, useNavigate, useParams } from "@solidjs/router";
import type * as A from "./api";
import * as client from "./client";
import { fileBlobs, filePath, isViewed, parse, type ParsedFile } from "./diffs";
import { ago, fullTime, shortOid, verdict } from "./format";
import { BranchIcon, ClosedIcon, CommitIcon } from "./icons";
import { useActions } from "./keymap";
import * as links from "./links";
import { eventReview, lastEvent } from "./live";
import { Markdown } from "./markdown";
import { retry } from "./retry";
import { Comments, ThreadFooter, useAction, type Drafting } from "./threads";
import { SubmitReview } from "./submit";
import { AuthorAvatar, AuthorName, BranchLink, DiffStat, ReviewStateBadge, ThreadStatePill } from "./ui";

/** A diff and its files as read for display. */
type Shown = { diff: Resource<A.Diff>; files: () => ParsedFile[] | undefined };

/** The review a page shows, and the code of its latest revision, shared by its tabs. */
type ReviewData = {
  review: () => A.ReviewDetail;
  commits: Resource<A.Commit[]>;
  diff: Resource<A.Diff>;
  files: () => ParsedFile[] | undefined;
  /** What the Files tab shows: the range in its URL, or else the latest revision. */
  shown: () => Shown;
  /** Whether the Files tab shows the latest revision, where threads are drawn and started. */
  shownLatest: () => boolean;
  /** What you have drafted on the review and not yet submitted. */
  draft: Resource<A.Draft>;
  /** Your draft and how to change it; absent once the review is closed. */
  drafting: () => Drafting | undefined;
  /** The files of the latest revision's diff you have viewed, and how to tick
      them; absent until they are read for that revision. */
  viewing: () => Viewing | undefined;
};

/** How long to wait before ticking or unticking a file again after the request fails, in ms. */
const viewedRetryDelays = [250, 500];

/** Which files of a diff you have viewed, and how to tick or untick one. */
export type Viewing = {
  viewed: (file: A.FileDiff) => boolean;
  set: (file: A.FileDiff, viewed: boolean) => Promise<void>;
};

const ReviewContext = createContext<ReviewData>();

export function useReview(): ReviewData {
  const r = useContext(ReviewContext);
  if (!r) throw new Error("useReview outside a review page");
  return r;
}

export function ReviewPage(props: ParentProps) {
  const params = useParams();
  const id = () => Number(params.id);
  const changed = () => {
    const e = lastEvent();
    return { id: id(), seq: e && eventReview(e.event) === id() ? e.seq : undefined };
  };
  const [review, { refetch }] = createResource(changed, ({ id }) => client.review(id));
  return (
    <main class="page">
      <Show when={review.error}>
        <p class="error">{String(review.error)}</p>
      </Show>
      <Show when={review.latest}>
        {(r) => (
          <Loaded review={r} refresh={() => void refetch()}>
            {props.children}
          </Loaded>
        )}
      </Show>
    </main>
  );
}

function ends(r: string): links.Range {
  const range = links.parseRange(r);
  if (!range) throw new Error(`not a range: ${r}`);
  return range;
}

function diffOf(range: () => string | undefined): Shown {
  const [diff] = createResource(range, (r) => client.diff(ends(r).from, ends(r).to));
  const files = createMemo(() => {
    const d = diff.latest;
    return d && parse(d);
  });
  return { diff, files };
}

function Loaded(props: ParentProps<{ review: () => A.ReviewDetail; refresh: () => void }>) {
  const params = useParams();
  const range = createMemo(() => links.rangeParam(links.revisionRange(latestRevision(props.review()))));
  const [commits] = createResource(range, (r) => client.commits(ends(r).from, ends(r).to));
  const latest = diffOf(range);
  const picked = diffOf(() => params.range);
  const shownLatest = () => params.range === undefined || params.range === range();
  const shown = () => (shownLatest() ? latest : picked);
  const [draft, { mutate: setDraft }] = createResource(() => props.review().id, client.draft);
  const drafting = createMemo((): Drafting | undefined => {
    const r = props.review();
    const id = r.id;
    switch (r.state.kind) {
      case "Closed":
        return undefined;
      case "Open":
      case "Approved":
        break;
    }
    return {
      review: id,
      latest: r.latest_revision,
      entries: draft.latest?.entries ?? [],
      add: async (request) => {
        const entry = await client.addDraftEntry(id, request);
        setDraft((d) => d && { ...d, entries: [...d.entries, entry] });
      },
      discard: async (entry) => {
        setDraft(await client.discardDraftEntry(id, entry));
      },
      submit: async (request) => {
        const submitted = await client.submit(id, request);
        setDraft((d) => d && { ...d, entries: [] });
        props.refresh();
        return submitted;
      },
    };
  });
  const [viewed, { mutate: setViewed }] = createResource(() => props.review().id, (id) => client.viewed(id));
  const viewing = createMemo((): Viewing | undefined => {
    const v = viewed.latest;
    const r = props.review();
    if (!v || v.review !== r.id) return undefined;
    const byPath = new Map(v.files.map((f) => [f.path, f]));
    return {
      viewed: (file) => isViewed(byPath, file),
      set: async (file, on) => {
        const path = filePath(file);
        const request = () =>
          on ? client.markViewed(r.id, path, fileBlobs(file)) : client.unmarkViewed(r.id, path);
        setViewed(await retry(request, viewedRetryDelays));
      },
    };
  });
  const data: ReviewData = { review: props.review, commits, ...latest, shown, shownLatest, draft, drafting, viewing };
  return (
    <ReviewContext.Provider value={data}>
      <Header />
      {props.children}
    </ReviewContext.Provider>
  );
}

function Header() {
  const { review, commits, files, drafting } = useReview();
  const r = review;
  const base = () => links.review(r().id);
  const navigate = useNavigate();
  useActions({
    Conversation_tab: () => navigate(base()),
    Commits_tab: () => navigate(`${base()}/commits`),
    Files_tab: () => navigate(`${base()}/files`),
  });
  const totals = () => {
    const fs = files();
    return fs && fs.reduce((t, f) => ({ a: t.a + f.additions, d: t.d + f.deletions }), { a: 0, d: 0 });
  };
  return (
    <header class="review-header">
      <h1>
        {r().title} <span class="muted">#{r().id}</span>
      </h1>
      <div class="review-meta">
        <ReviewStateBadge state={r().state} />
        <span>
          <b><AuthorName author={r().author} /></b> wants to merge into <BranchLink name={r().base} /> from <BranchLink name={r().branch} />
        </span>
      </div>
      <nav class="tabs">
        <Link href={base()} end activeClass="active">
          Conversation <span class="counter">{r().threads.length}</span>
        </Link>
        <Link href={`${base()}/commits`} activeClass="active">
          Commits <span class="counter">{commits.latest?.length ?? "…"}</span>
        </Link>
        <Link href={links.files(r().id)} activeClass="active">
          Files changed <span class="counter">{files()?.length ?? "…"}</span>
        </Link>
        <span class="tabs-end">
          <Show when={totals()}>{(t) => <DiffStat additions={t().a} deletions={t().d} />}</Show>
          <Show when={drafting()}>{(d) => <SubmitReview drafting={d()} verdicts={r().verdicts} />}</Show>
        </span>
      </nav>
    </header>
  );
}

export function revision(r: A.ReviewDetail, n: A.RevisionNo): A.Revision {
  const rev = r.revisions.find((v) => v.n === n);
  if (!rev) throw new Error(`review ${r.id} has no revision ${n}`);
  return rev;
}

/** The revision the tabs show: the latest. */
export const latestRevision = (r: A.ReviewDetail): A.Revision => revision(r, r.latest_revision);

const sameRange = (a: links.Range, b: links.Range) => a.from === b.from && a.to === b.to;

/** What a range is to the review: one of its commits, one of its revisions, or two commits. */
function describe(r: A.ReviewDetail, commits: A.Commit[], range: links.Range): string {
  const commit = commits.find((c) => {
    const cr = links.commitRange(c);
    return cr && sameRange(cr, range);
  });
  if (commit) return `commit ${shortOid(commit.oid)}: ${commit.subject}`;
  const rev = r.revisions.find((v) => sameRange(links.revisionRange(v), range));
  if (rev) return `revision ${rev.n}`;
  return `${shortOid(range.from)}..${shortOid(range.to)}`;
}

/** Above the Files tab when it shows a range of its URL rather than the latest revision. */
export function RangeBanner() {
  const params = useParams();
  const { review, commits } = useReview();
  return (
    <Show when={params.range === undefined ? undefined : links.parseRange(params.range)}>
      {(range) => (
        <div class="range-banner">
          <span>
            Showing changes from <b>{describe(review(), commits.latest ?? [], range())}</b>
          </span>
          <Link href={links.files(review().id)}>Show the latest revision</Link>
        </div>
      )}
    </Show>
  );
}

type Item =
  | { kind: "revision"; at: A.Time; revision: A.Revision }
  | { kind: "batch"; at: A.Time; batch: A.Batch; started: A.Thread[] };

function timeline(r: A.ReviewDetail): Item[] {
  const firstBatch = new Map<A.ThreadNo, A.BatchNo>();
  for (const b of r.batches) for (const t of b.threads) if (!firstBatch.has(t)) firstBatch.set(t, b.n);
  const items: Item[] = [
    ...r.revisions.map((revision): Item => ({ kind: "revision", at: revision.seen_at, revision })),
    ...r.batches.map(
      (batch): Item => ({
        kind: "batch",
        at: batch.submitted_at,
        batch,
        started: r.threads.filter((t) => firstBatch.get(t.n) === batch.n),
      }),
    ),
  ];
  return items.sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
}

export function Conversation() {
  const { review } = useReview();
  const r = review;
  return (
    <div class="conversation">
      <div class="timeline">
        <TimelineCard author={r().author} head={<>opened this review</>} at={r().revisions[0]?.seen_at}>
          <Show when={r().body} fallback={<p class="muted body">No description provided.</p>}>
            {(body) => (
              <div class="body">
                <Markdown source={body()} />
              </div>
            )}
          </Show>
        </TimelineCard>
        <For each={timeline(r())}>{(item) => <TimelineItem item={item} author={r().author} />}</For>
        <Show when={r().valid_transitions.some((m) => m.kind === "Closed")}>
          <CloseReview review={r().id} />
        </Show>
      </div>
      <Sidebar review={r()} />
    </div>
  );
}

/** Closes the review; the page shows it closed when the event arrives. */
function CloseReview(props: { review: A.ReviewId }) {
  const action = useAction();
  const close = () =>
    void action.run(async () => {
      await client.patchReview(props.review, { state: { kind: "Closed" } });
    });
  return (
    <div class="review-close">
      <Show when={action.error()}>{(e) => <span class="composer-error">{e()}</span>}</Show>
      <button class="button" disabled={action.busy()} onClick={close}>
        <ClosedIcon class="state-icon state-closed" /> Close review
      </button>
    </div>
  );
}

function TimelineCard(props: ParentProps<{ author: A.Author; head: any; at?: A.Time; class?: string }>) {
  return (
    <div class="timeline-card">
      <AuthorAvatar author={props.author} size={40} />
      <section class={`card ${props.class ?? ""}`}>
        <div class="card-head">
          <b><AuthorName author={props.author} /></b> {props.head}
          <Show when={props.at}>
            {(at) => (
              <span class="muted" title={fullTime(at())}>
                {" "}
                · {ago(at())}
              </span>
            )}
          </Show>
        </div>
        {props.children}
      </section>
    </div>
  );
}

function TimelineItem(props: { item: Item; author: A.Author }) {
  const item = props.item;
  switch (item.kind) {
    case "revision":
      return <RevisionItem revision={item.revision} author={props.author} />;
    case "batch":
      return <BatchItem batch={item.batch} started={item.started} />;
  }
}

function RevisionItem(props: { revision: A.Revision; author: A.Author }) {
  const { review } = useReview();
  const v = props.revision;
  const href = () => links.files(review().id, links.revisionRange(v));
  return (
    <div class="timeline-event">
      <span class="event-badge">
        <CommitIcon />
      </span>
      <span>
        <b><AuthorName author={props.author} /></b> {v.n === 1 ? "started" : "pushed"} <Link href={href()}>revision {v.n}</Link>{" "}
        <Link href={links.commit(v.head)} class="oid-link">
          <code class="oid">{shortOid(v.head)}</code>
        </Link>
        <span class="muted"> on </span>
        <Link href={links.commit(v.base)} class="oid-link">
          <code class="oid">{shortOid(v.base)}</code>
        </Link>
        <span class="muted" title={fullTime(v.seen_at)}>
          {" "}
          · {ago(v.seen_at)}
        </span>
      </span>
    </div>
  );
}

/** A link to a revision's diff, by its number. */
function RevisionLink(props: { n: A.RevisionNo }) {
  const { review } = useReview();
  const href = () => links.files(review().id, links.revisionRange(revision(review(), props.n)));
  return <Link href={href()}>revision {props.n}</Link>;
}

function BatchItem(props: { batch: A.Batch; started: A.Thread[] }) {
  const b = props.batch;
  return (
    <TimelineCard
      author={b.author}
      class={`card-${b.verdict.kind.toLowerCase()}`}
      head={
        <>
          <span class={`verdict verdict-${b.verdict.kind.toLowerCase()}`}>{verdict(b.verdict)}</span> on{" "}
          <RevisionLink n={b.revision} />
        </>
      }
      at={b.submitted_at}
    >
      <Show when={b.body}>
        {(body) => (
          <div class="body">
            <Markdown source={body()} />
          </div>
        )}
      </Show>
      <For each={props.started}>{(t) => <ThreadView thread={t} />}</For>
    </TimelineCard>
  );
}

function ThreadView(props: { thread: A.Thread }) {
  const { review, drafting } = useReview();
  const t = props.thread;
  const quoted = () => t.quoted.replace(/\n$/, "").split("\n");
  const href = () =>
    links.files(review().id, links.revisionRange(revision(review(), t.revision))) +
    links.anchor({ path: t.path, line: { side: t.side, line: t.line_start } });
  return (
    <div class="thread">
      <div class="thread-head">
        <Link href={href()} class="thread-path-link">
          <code class="thread-path">
            {t.path}
            <span class="muted">:{t.line_start === t.line_end ? t.line_start : `${t.line_start}–${t.line_end}`}</span>
          </code>
        </Link>
        <span class="thread-head-end">
          <Show when={t.anchor.kind === "Outdated"}>
            <span class="pill pill-outdated">Outdated</span>
          </Show>
          <ThreadStatePill state={t.state} />
        </span>
      </div>
      <div class="quoted">
        <For each={quoted()}>
          {(l, i) => (
            <div class="quoted-line">
              <span class="no">{t.line_start + i()}</span>
              <span class="text">{l}</span>
            </div>
          )}
        </For>
      </div>
      <Comments comments={t.comments} />
      <ThreadFooter thread={t} drafting={drafting()} />
    </div>
  );
}

function Sidebar(props: { review: A.ReviewDetail }) {
  const r = () => props.review;
  const threads = (kind: A.ThreadState["kind"]) => r().threads.filter((t) => t.state.kind === kind).length;
  return (
    <aside class="sidebar">
      <section>
        <h3>Branches</h3>
        <div class="side-branch">
          <BranchIcon /> <BranchLink name={r().branch} />
        </div>
        <div class="muted side-into">into</div>
        <div class="side-branch">
          <BranchIcon /> <BranchLink name={r().base} />
        </div>
      </section>
      <section>
        <h3>Threads</h3>
        <Show when={r().threads.length > 0} fallback={<div class="muted">None yet</div>}>
          <div class="side-threads">
            <span class="pill pill-open">{threads("Open")} open</span>
            <span class="pill pill-addressed">{threads("Addressed")} addressed</span>
            <span class="pill pill-resolved">{threads("Resolved")} resolved</span>
          </div>
        </Show>
      </section>
      <section>
        <h3>Revisions</h3>
        <ol class="side-revisions">
          <For each={[...r().revisions].reverse()}>
            {(v) => (
              <li>
                <Link
                  href={links.files(r().id, links.revisionRange(v))}
                  class="side-revision"
                  title={`The changes of revision ${v.n}`}
                >
                  <span class={v.n === r().latest_revision ? "rev-no rev-latest" : "rev-no"}>{v.n}</span>
                  <code class="oid">{shortOid(v.head)}</code>
                </Link>
                <span class="muted" title={fullTime(v.seen_at)}>
                  {ago(v.seen_at)}
                </span>
              </li>
            )}
          </For>
        </ol>
      </section>
    </aside>
  );
}
