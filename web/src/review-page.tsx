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
import { isCollapsed } from "./collapsed-threads";
import { fileBlobs, filePath, isViewed, parse, type ParsedFile } from "./diffs";
import { ago, fullTime, shortOid, verdict } from "./format";
import { BranchIcon, ClosedIcon, CommitIcon } from "./icons";
import { useActions } from "./keymap";
import * as links from "./links";
import { eventReview, lastEvent } from "./live";
import { Markdown } from "./markdown";
import { me } from "./me";
import {
  betweenRange,
  choices,
  compared,
  label,
  latestPatchset,
  movedBase,
  ownRange,
  pushedRange,
  patchset,
  touched,
  type Compared,
} from "./patchsets";
import { retry } from "./retry";
import { Comments, Quoted, ThreadCollapseButton, ThreadFooter, useAction, type Drafting } from "./threads";
import { SubmitReview } from "./submit";
import { timeline, type Item } from "./timeline";
import { AuthorAvatar, AuthorName, BranchLink, DiffStat, Message, ReviewStateBadge, ThreadStatePill } from "./ui";

/** A diff and its files as read for display. */
type Shown = { diff: Resource<A.Diff>; files: () => ParsedFile[] | undefined };

/** The review a page shows, and the code of its latest patchset, shared by its tabs. */
type ReviewData = {
  review: () => A.ReviewDetail;
  commits: Resource<A.Commit[]>;
  diff: Resource<A.Diff>;
  files: () => ParsedFile[] | undefined;
  /** What the Files tab shows: the range in its URL, or else the latest patchset. */
  shown: () => Shown;
  /** Whether the Files tab shows the latest patchset, where threads are drawn and started. */
  shownLatest: () => boolean;
  /** When the Files tab compares two patchsets whose bases differ. */
  rebased: () => Rebased | undefined;
  /** What you have drafted on the review and not yet submitted. */
  draft: Resource<A.Draft>;
  /** Your draft and how to change it; absent once the review is closed. */
  drafting: () => Drafting | undefined;
  /** The files of the latest patchset's diff you have viewed, and how to tick
      them; absent until they are read for that patchset. */
  viewing: () => Viewing | undefined;
};

/** Two patchsets compared head to head across a moved base, and the paths
    their own diffs change, absent until read. */
export type Rebased = { from: A.Patchset; to: A.Patchset; touched: () => ReadonlySet<string> | undefined };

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
        <p class="error">
          <Message text={String(review.error)} />
        </p>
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
  const range = createMemo(() => links.rangeParam(ownRange(latestPatchset(props.review()))));
  const [commits] = createResource(range, (r) => client.commits(ends(r).from, ends(r).to));
  const latest = diffOf(range);
  const picked = diffOf(() => params.range);
  const shownLatest = () => params.range === undefined || params.range === range();
  const shown = () => (shownLatest() ? latest : picked);
  const moved = createMemo(
    () => {
      const g = params.range === undefined ? undefined : links.parseRange(params.range);
      return movedBase(g && compared(props.review(), g));
    },
    undefined,
    { equals: (a, b) => a?.from.n === b?.from.n && a?.to.n === b?.to.n },
  );
  const [owns] = createResource(moved, async ({ from, to }) =>
    touched(await Promise.all([from, to].map((v) => client.diff(v.base, v.head)))),
  );
  const rebased = (): Rebased | undefined => {
    const m = moved();
    return m && { from: m.from, to: m.to, touched: () => owns.latest };
  };
  /** Read again on a new patchset, which moves the lines of drafted threads. */
  const drafted = createMemo(() => ({ id: props.review().id, latest: props.review().latest_patchset }), undefined, {
    equals: (a, b) => a?.id === b?.id && a?.latest === b?.latest,
  });
  const [draft, { mutate: setDraft }] = createResource(drafted, ({ id }) => client.draft(id));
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
      entries: draft.latest?.entries ?? [],
      add: async (request) => {
        const entry = await client.addDraftEntry(id, request);
        setDraft((d) => d && { ...d, entries: [...d.entries, entry] });
      },
      publish: async (request) => {
        const entry = await client.addDraftEntry(id, request);
        try {
          await client.submit(id, { verdict: { kind: "Comment" } });
        } catch (e) {
          setDraft((d) => d && { ...d, entries: [...d.entries, entry] });
          throw e;
        }
        props.refresh();
      },
      edit: async (entry, body) => {
        const edited = await client.editDraftEntry(id, entry, { body });
        setDraft((d) => d && { ...d, entries: d.entries.map((e) => (e.id === entry ? edited : e)) });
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
  const data: ReviewData = {
    review: props.review,
    commits,
    ...latest,
    shown,
    shownLatest,
    rebased,
    draft,
    drafting,
    viewing,
  };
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
          <Show when={drafting()}>{(d) => <SubmitReview drafting={d()} files={files()} verdicts={r().verdicts} />}</Show>
        </span>
      </nav>
    </header>
  );
}

const sameRange = (a: links.Range, b: links.Range) => a.from === b.from && a.to === b.to;

/** What a range is to the review: its patchsets compared, one of its commits, or two commits. */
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

/** The range in the Files tab's URL, if it shows one rather than the latest patchset. */
function useShownRange(): () => links.Range | undefined {
  const params = useParams();
  return () => (params.range === undefined ? undefined : links.parseRange(params.range));
}

/** Above the Files tab: what it shows, the patchset picker, and a link back to the latest patchset. */
export function PatchsetBar() {
  const range = useShownRange();
  const { review, commits } = useReview();
  return (
    <Show when={range() || review().patchsets.length > 1}>
      <div class="range-banner">
        <span class="range-name">
          <Show when={review().patchsets.length > 1}>
            <PatchsetPicker />
          </Show>
          <span>
            Showing{" "}
            <b>
              {(() => {
                const g = range();
                return g ? describe(review(), commits.latest ?? [], g) : `the latest patchset (${review().latest_patchset})`;
              })()}
            </b>
          </span>
        </span>
        <Show when={range()}>
          <Link href={links.files(review().id)}>Show the latest patchset</Link>
        </Show>
      </div>
    </Show>
  );
}

/** Chooses what the Files tab shows: the latest patchset, the changes since an
    older one or the viewer's last review, or between any two patchsets. */
function PatchsetPicker() {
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
        return { from: review().latest_patchset - 1, to: review().latest_patchset };
    }
  };
  const compare = (from: A.PatchsetNo, to: A.PatchsetNo) => {
    const r = review();
    close();
    navigate(links.files(r.id, betweenRange(patchset(r, from), patchset(r, Math.max(to, from + 1)))));
  };
  const isShown = (c: { range?: links.Range }) => {
    const g = range();
    return c.range === undefined ? g === undefined : g !== undefined && sameRange(c.range, g);
  };
  return (
    <details class="picker" ref={menu}>
      <summary class="button">Patchsets ▾</summary>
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
          Compare patchset
          <select
            aria-label="From patchset"
            value={pair().from}
            onChange={(e) => compare(Number(e.currentTarget.value), pair().to)}
          >
            <For each={review().patchsets.filter((v) => v.n < review().latest_patchset)}>
              {(v) => <option value={v.n}>{v.n}</option>}
            </For>
          </select>
          to
          <select
            aria-label="To patchset"
            value={pair().to}
            onChange={(e) => compare(pair().from, Number(e.currentTarget.value))}
          >
            <For each={review().patchsets.filter((v) => v.n > pair().from)}>
              {(v) => <option value={v.n}>{v.n}</option>}
            </For>
          </select>
        </div>
      </div>
    </details>
  );
}

export function Conversation() {
  const { review } = useReview();
  const r = review;
  return (
    <div class="conversation">
      <div class="timeline">
        <TimelineCard author={r().author} head={<>opened this review</>} at={r().patchsets[0]?.seen_at}>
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
      <Show when={action.error()}>{(e) => <span class="composer-error"><Message text={e()} /></span>}</Show>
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
    case "patchset":
      return <PatchsetItem patchset={item.patchset} author={props.author} />;
    case "batch":
      return <BatchItem batch={item.batch} started={item.started} />;
    case "closed":
      return <ClosedItem closed={item.closed} />;
  }
}

function ClosedItem(props: { closed: A.Closure }) {
  const c = props.closed;
  return (
    <div class="timeline-event">
      <span class="event-badge event-closed">
        <ClosedIcon />
      </span>
      <span>
        <b>
          <AuthorName author={c.by} />
        </b>{" "}
        closed this
        <span class="muted" title={fullTime(c.at)}>
          {" "}
          · {ago(c.at)}
        </span>
      </span>
    </div>
  );
}

function PatchsetItem(props: { patchset: A.Patchset; author: A.Author }) {
  const { review } = useReview();
  const v = props.patchset;
  const href = () => links.files(review().id, pushedRange(review(), v));
  return (
    <div class="timeline-event">
      <span class="event-badge">
        <CommitIcon />
      </span>
      <span>
        <b><AuthorName author={props.author} /></b> {v.n === 1 ? "started" : "pushed"} <Link href={href()}>patchset {v.n}</Link>{" "}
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

/** A link to a patchset's diff, by its number. */
function PatchsetLink(props: { n: A.PatchsetNo }) {
  const { review } = useReview();
  const href = () => links.files(review().id, ownRange(patchset(review(), props.n)));
  return <Link href={href()}>patchset {props.n}</Link>;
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
          <PatchsetLink n={b.patchset} />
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
  const href = () =>
    links.files(review().id, ownRange(patchset(review(), t.patchset))) +
    links.anchor({ path: t.path, line: { side: t.side, line: t.line_start } });
  return (
    <div class="thread" classList={{ "thread-collapsed": isCollapsed(t) }}>
      <div class="thread-head">
        <ThreadCollapseButton thread={t} />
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
      <Show when={!isCollapsed(t)}>
        <Quoted quoted={t.quoted} from={t.line_start} />
        <Comments comments={t.comments} />
        <ThreadFooter thread={t} drafting={drafting()} />
      </Show>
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
        <h3>Patchsets</h3>
        <ol class="side-patchsets">
          <For each={[...r().patchsets].reverse()}>
            {(v) => (
              <li>
                <Link
                  href={links.files(r().id, ownRange(v))}
                  class="side-patchset"
                  title={`The changes of patchset ${v.n}`}
                >
                  <span class={v.n === r().latest_patchset ? "patchset-no patchset-latest" : "patchset-no"}>{v.n}</span>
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
