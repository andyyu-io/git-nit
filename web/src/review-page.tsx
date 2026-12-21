import { createContext, createResource, For, Show, useContext, type ParentProps } from "solid-js";
import { A as Link, useParams } from "@solidjs/router";
import type * as A from "./api";
import * as client from "./client";
import { ago, reviewState, shortOid, threadState, verdict } from "./format";
import { eventReview, lastEvent } from "./live";

const ReviewContext = createContext<() => A.ReviewDetail>();

/** The review the page shows, for its tabs. */
export function useReview(): () => A.ReviewDetail {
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
      <Link href="/" class="muted">
        ← Reviews
      </Link>
      <Show when={review.error}>
        <p class="error">{String(review.error)}</p>
      </Show>
      <Show when={review.latest}>
        {(r) => (
          <ReviewContext.Provider value={r}>
            <Header review={r()} />
            {props.children}
          </ReviewContext.Provider>
        )}
      </Show>
    </main>
  );
}

function Header(props: { review: A.ReviewDetail }) {
  const r = () => props.review;
  const base = () => `/reviews/${r().id}`;
  return (
    <header class="review-header">
      <h1>
        {r().title} <span class="muted">#{r().id}</span>
      </h1>
      <div>
        <span class={`state state-${r().state.kind.toLowerCase()}`}>{reviewState(r().state)}</span>{" "}
        {r().author} wants to merge <code>{r().branch}</code> into <code>{r().base}</code>
      </div>
      <nav class="tabs">
        <Link href={base()} end activeClass="active">
          Conversation
        </Link>
        <Link href={`${base()}/commits`} activeClass="active">
          Commits
        </Link>
        <Link href={`${base()}/files`} activeClass="active">
          Files changed
        </Link>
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
  const r = useReview();
  return (
    <>
      <Show when={r().body}>
        <section class="card">
          <div class="card-head">
            <b>{r().author}</b>
          </div>
          <pre class="body">{r().body}</pre>
        </section>
      </Show>
      <For each={timeline(r())}>{(item) => <TimelineItem item={item} />}</For>
    </>
  );
}

function TimelineItem(props: { item: Item }) {
  const item = props.item;
  switch (item.kind) {
    case "revision":
      return <RevisionItem revision={item.revision} />;
    case "batch":
      return <BatchItem batch={item.batch} started={item.started} />;
  }
}

function RevisionItem(props: { revision: A.Revision }) {
  return (
    <div class="event muted">
      Revision {props.revision.n}: <code>{shortOid(props.revision.head)}</code> on{" "}
      <code>{shortOid(props.revision.base)}</code> · {ago(props.revision.seen_at)}
    </div>
  );
}

function BatchItem(props: { batch: A.Batch; started: A.Thread[] }) {
  const b = props.batch;
  return (
    <section class="card">
      <div class="card-head">
        <b>{b.author}</b> {verdict(b.verdict)} on revision {b.revision} · {ago(b.submitted_at)}
      </div>
      <Show when={b.body}>
        <pre class="body">{b.body}</pre>
      </Show>
      <For each={props.started}>{(t) => <ThreadView thread={t} />}</For>
    </section>
  );
}

function ThreadView(props: { thread: A.Thread }) {
  const t = props.thread;
  return (
    <div class="thread">
      <div class="thread-head">
        <code>
          {t.path}:{t.line_start === t.line_end ? t.line_start : `${t.line_start}-${t.line_end}`}
        </code>
        <span class={`state state-${t.state.kind.toLowerCase()}`}>{threadState(t.state)}</span>
        <Show when={t.anchor.kind === "Outdated"}>
          <span class="state">Outdated</span>
        </Show>
      </div>
      <pre class="quoted">{t.quoted}</pre>
      <For each={t.comments}>
        {(c) => (
          <div class="comment">
            <div class="muted">
              <b>{c.author}</b> · {ago(c.created_at)}
            </div>
            <pre class="body">{c.body}</pre>
            <Show when={c.suggestion}>
              <pre class="suggestion">{c.suggestion}</pre>
            </Show>
          </div>
        )}
      </For>
    </div>
  );
}
