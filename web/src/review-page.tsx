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
import { A as Link, useParams } from "@solidjs/router";
import type * as A from "./api";
import * as client from "./client";
import { parse, type ParsedFile } from "./diffs";
import { ago, fullTime, shortOid, verdict } from "./format";
import { BranchIcon, CommitIcon } from "./icons";
import { eventReview, lastEvent } from "./live";
import { Markdown } from "./markdown";
import { AuthorAvatar, AuthorName, DiffStat, ReviewStateBadge, ThreadStatePill } from "./ui";

/** The review a page shows, and the code of its latest revision, shared by its tabs. */
type ReviewData = {
  review: () => A.ReviewDetail;
  commits: Resource<A.Commit[]>;
  diff: Resource<A.Diff>;
  files: () => ParsedFile[] | undefined;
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
  const [review] = createResource(changed, ({ id }) => client.review(id));
  return (
    <main class="page">
      <Show when={review.error}>
        <p class="error">{String(review.error)}</p>
      </Show>
      <Show when={review.latest}>{(r) => <Loaded review={r}>{props.children}</Loaded>}</Show>
    </main>
  );
}

function Loaded(props: ParentProps<{ review: () => A.ReviewDetail }>) {
  const range = createMemo(() => {
    const rev = latestRevision(props.review());
    return `${rev.base}..${rev.head}`;
  });
  const ends = (r: string) => {
    const [from, to] = r.split("..");
    if (!from || !to) throw new Error(`not a range: ${r}`);
    return { from, to };
  };
  const [commits] = createResource(range, (r) => client.commits(ends(r).from, ends(r).to));
  const [diff] = createResource(range, (r) => client.diff(ends(r).from, ends(r).to));
  const files = createMemo(() => {
    const d = diff.latest;
    return d && parse(d);
  });
  const data: ReviewData = { review: props.review, commits, diff, files };
  return (
    <ReviewContext.Provider value={data}>
      <Header />
      {props.children}
    </ReviewContext.Provider>
  );
}

function Header() {
  const { review, commits, files } = useReview();
  const r = review;
  const base = () => `/reviews/${r().id}`;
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
          <b><AuthorName author={r().author} /></b> wants to merge into <code class="branch">{r().base}</code> from{" "}
          <code class="branch">{r().branch}</code>
        </span>
      </div>
      <nav class="tabs">
        <Link href={base()} end activeClass="active">
          Conversation <span class="counter">{r().threads.length}</span>
        </Link>
        <Link href={`${base()}/commits`} activeClass="active">
          Commits <span class="counter">{commits.latest?.length ?? "…"}</span>
        </Link>
        <Link href={`${base()}/files`} activeClass="active">
          Files changed <span class="counter">{files()?.length ?? "…"}</span>
        </Link>
        <span class="tabs-end">
          <Show when={totals()}>{(t) => <DiffStat additions={t().a} deletions={t().d} />}</Show>
        </span>
      </nav>
    </header>
  );
}

/** The revision the tabs show: the latest. */
export function latestRevision(r: A.ReviewDetail): A.Revision {
  const rev = r.revisions.find((v) => v.n === r.latest_revision);
  if (!rev) throw new Error(`review ${r.id} has no revision ${r.latest_revision}`);
  return rev;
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
      </div>
      <Sidebar review={r()} />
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
  const v = props.revision;
  return (
    <div class="timeline-event">
      <span class="event-badge">
        <CommitIcon />
      </span>
      <span>
        <b><AuthorName author={props.author} /></b> {v.n === 1 ? "started" : "pushed"} revision {v.n}{" "}
        <code class="oid">{shortOid(v.head)}</code>
        <span class="muted"> on </span>
        <code class="oid">{shortOid(v.base)}</code>
        <span class="muted" title={fullTime(v.seen_at)}>
          {" "}
          · {ago(v.seen_at)}
        </span>
      </span>
    </div>
  );
}

function BatchItem(props: { batch: A.Batch; started: A.Thread[] }) {
  const b = props.batch;
  return (
    <TimelineCard
      author={b.author}
      class={`card-${b.verdict.kind.toLowerCase()}`}
      head={
        <>
          <span class={`verdict verdict-${b.verdict.kind.toLowerCase()}`}>{verdict(b.verdict)}</span> on revision{" "}
          {b.revision}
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
  const t = props.thread;
  const quoted = () => t.quoted.replace(/\n$/, "").split("\n");
  return (
    <div class="thread">
      <div class="thread-head">
        <code class="thread-path">
          {t.path}
          <span class="muted">:{t.line_start === t.line_end ? t.line_start : `${t.line_start}–${t.line_end}`}</span>
        </code>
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
      <For each={t.comments}>
        {(c) => (
          <div class="comment">
            <AuthorAvatar author={c.author} size={24} />
            <div class="comment-main">
              <div>
                <b>
                  <AuthorName author={c.author} />
                </b>{" "}
                <span class="muted" title={fullTime(c.created_at)}>
                  {ago(c.created_at)}
                </span>
              </div>
              <div class="body">
                <Markdown source={c.body} />
              </div>
              <Show when={c.suggestion}>
                {(s) => (
                  <div class="suggestion">
                    <div class="suggestion-head">Suggested change</div>
                    <pre>{s()}</pre>
                  </div>
                )}
              </Show>
            </div>
          </div>
        )}
      </For>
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
          <BranchIcon /> <code class="branch">{r().branch}</code>
        </div>
        <div class="muted side-into">into</div>
        <div class="side-branch">
          <BranchIcon /> <code class="branch">{r().base}</code>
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
                <span class={v.n === r().latest_revision ? "rev-no rev-latest" : "rev-no"}>{v.n}</span>
                <code class="oid">{shortOid(v.head)}</code>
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
