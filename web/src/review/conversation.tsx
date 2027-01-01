import { createMemo, For, Show, type JSX, type ParentProps } from "solid-js";
import { A as Link } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { isCollapsed } from "../threads/collapsed-threads";
import { ago, fullTime, outcome, verdict } from "../lib/format";
import { CommitIcon } from "../ui/icons";
import { keptSignals } from "../lib/kept-signals";
import * as links from "../lib/links";
import { Markdown } from "../code/markdown";
import { ownRange, pushedRange, snapshot, snapshotChange, type BaseChange, type SnapshotChange } from "./snapshots";
import { useAction } from "../lib/action";
import { AnchorPill, Comments, ThreadCollapseButton, ThreadNumber, ThreadPath } from "../threads/comments";
import { reviewing, written, type Drafting } from "../threads/draft";
import { MarkdownEditor } from "../threads/editor";
import { Quoted } from "../threads/quoted";
import { ThreadFooter } from "../threads/thread-footer";
import { timeline, type Item } from "./timeline";
import { ActionError, AuthorAvatar, AuthorName, BranchLink, CommitLink, ReviewStateIcon, ThreadStatePill } from "../ui/ui";
import { useReview } from "./review-data";
import { Sidebar } from "./sidebar";

/** The text of each review's comment box. */
const reviewCommentTexts = keptSignals("");

export function Conversation() {
  const { review, drafting } = useReview();
  const r = review;
  return (
    <div class="conversation">
      <div class="timeline">
        <TimelineCard author={r().author} head={<Opened review={r()} />} at={r().snapshots[0]?.seen_at}>
          <Show when={r().body} fallback={<p class="muted body">No description provided.</p>}>
            {(body) => (
              <div class="body">
                <Markdown source={body()} />
              </div>
            )}
          </Show>
        </TimelineCard>
        <For each={timeline(r())}>{(item) => <TimelineItem item={item} author={r().author} />}</For>
        <Show when={drafting()}>{(d) => <ReviewCommentBox drafting={d()} />}</Show>
        <Show when={r().valid_transitions.length > 0}>
          <CloseReview review={r().id} outcomes={r().valid_transitions} />
        </Show>
      </div>
      <Sidebar review={r()} />
    </div>
  );
}

/** A box to comment on the review as a whole. It publishes at once, even when
    you have started a review, whose draft stays pending. */
function ReviewCommentBox(props: { drafting: Drafting }) {
  const signal = createMemo(() => reviewCommentTexts(String(props.drafting.review)));
  const text = () => signal()[0]();
  const action = useAction();
  const comment = () => {
    const [sent, setText] = signal();
    const body = written(sent());
    if (body === undefined) return;
    void action.run(async () => {
      await props.drafting.commentOnReview(body);
      setText((now) => (now === body ? "" : now));
    });
  };
  return (
    <div class="review-comment">
      <MarkdownEditor
        class="composer-text"
        placeholder="Leave a comment on the review as a whole"
        value={text()}
        onInput={(t) => signal()[1](t)}
        submit={comment}
      />
      <ActionError error={action.error()} />
      <div class="composer-actions">
        <span class="muted">
          Markdown. ⌘/Ctrl+Enter to comment.
          <Show when={reviewing(props.drafting)}> Your pending review isn't submitted with it.</Show>
        </span>
        <button
          class="button button-primary"
          disabled={action.busy() || written(text()) === undefined}
          onClick={comment}
        >
          Comment
        </button>
      </div>
    </div>
  );
}

/** What closing a review with an outcome is called. */
function closeAs(outcome: A.ReviewOutcome): string {
  switch (outcome.kind) {
    case "Merged":
      return "Close as merged";
    case "Cancelled":
      return "Cancel review";
  }
}

/** Closes the review; the page shows it closed when the event arrives. */
function CloseReview(props: { review: A.ReviewId; outcomes: A.ReviewOutcome[] }) {
  const action = useAction();
  const close = (outcome: A.ReviewOutcome) =>
    void action.run(async () => {
      await client.patchReview(props.review, { state: outcome });
    });
  return (
    <div class="review-close">
      <ActionError error={action.error()} />
      <For each={props.outcomes}>
        {(outcome) => (
          <button class="button" disabled={action.busy()} onClick={() => close(outcome)}>
            <ReviewStateIcon state={outcome} class={`state-icon state-${outcome.kind.toLowerCase()}`} /> {closeAs(outcome)}
          </button>
        )}
      </For>
    </div>
  );
}

/** When something happened, after what it was. */
function When(props: { at: A.Time }) {
  return (
    <span class="muted" title={fullTime(props.at)}>
      {" "}
      · {ago(props.at)}
    </span>
  );
}

function TimelineCard(props: ParentProps<{ author: A.Author; head: JSX.Element; at?: A.Time; class?: string }>) {
  return (
    <div class="timeline-card">
      <AuthorAvatar author={props.author} size={40} />
      <section class={`card ${props.class ?? ""}`}>
        <div class="card-head">
          <b><AuthorName author={props.author} /></b> {props.head}
          <Show when={props.at}>
            {(at) => <When at={at()} />}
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
    case "snapshot":
      return <SnapshotItem snapshot={item.snapshot} author={props.author} />;
    case "batch":
      return <BatchItem batch={item.batch} started={item.started} />;
    case "comment":
      return <ReviewCommentItem comment={item.comment} />;
    case "closed":
      return <ClosedItem closed={item.closed} />;
  }
}

function ClosedItem(props: { closed: A.Closure }) {
  const c = props.closed;
  return (
    <div class="timeline-event">
      <span class={`event-badge event-${c.outcome.kind.toLowerCase()}`}>
        <ReviewStateIcon state={c.outcome} />
      </span>
      <span>
        <b>
          <AuthorName author={c.by} />
        </b>{" "}
        {outcome(c.outcome)}
        <When at={c.at} />
      </span>
    </div>
  );
}

/** The opening card's head: the review was opened on its first snapshot. */
function Opened(props: { review: A.ReviewDetail }) {
  const first = () => snapshot(props.review, 1);
  return (
    <>
      opened this review on <Link href={links.files(props.review.id, ownRange(first()))}>snapshot 1</Link>
    </>
  );
}

function BaseChanged(props: { base: BaseChange }) {
  return (
    <>
      changed the base from <BranchLink name={props.base.from} /> to <BranchLink name={props.base.to} />
    </>
  );
}

/** What a snapshot's link shows: what its push changed, or its own changes. */
function changeRange(r: A.ReviewDetail, v: A.Snapshot, change: SnapshotChange) {
  switch (change.kind) {
    case "pushed":
      return pushedRange(r, v);
    case "rebased":
      return ownRange(v);
  }
}

function SnapshotItem(props: { snapshot: A.Snapshot; author: A.Author }) {
  const { review } = useReview();
  const v = props.snapshot;
  const change = () => snapshotChange(review(), v);
  const href = () => links.files(review().id, changeRange(review(), v, change()));
  const what = (): JSX.Element => {
    const c = change();
    switch (c.kind) {
      case "pushed":
        return (
          <>
            pushed <Link href={href()}>snapshot {v.n}</Link>
            <Show when={c.base}>{(base) => <> and <BaseChanged base={base()} /></>}</Show>
          </>
        );
      case "rebased":
        return (
          <>
            <BaseChanged base={c.base} /> in <Link href={href()}>snapshot {v.n}</Link>
          </>
        );
    }
  };
  return (
    <div class="timeline-event">
      <span class="event-badge">
        <CommitIcon />
      </span>
      <span>
        <b><AuthorName author={props.author} /></b> {what()}{" "}
        <CommitLink oid={v.head} />
        <span class="muted"> on </span>
        <CommitLink oid={v.base} />
        <When at={v.seen_at} />
      </span>
    </div>
  );
}

/** A link to a snapshot's diff, by its number. */
function SnapshotLink(props: { n: A.SnapshotNo }) {
  const { review } = useReview();
  const href = () => links.files(review().id, ownRange(snapshot(review(), props.n)));
  return <Link href={href()}>snapshot {props.n}</Link>;
}

function BatchItem(props: { batch: A.Batch; started: A.Thread[] }) {
  const b = props.batch;
  return (
    <TimelineCard
      author={b.author}
      class={b.verdict && `card-${b.verdict.kind.toLowerCase()}`}
      head={
        <>
          <span class={b.verdict ? `verdict verdict-${b.verdict.kind.toLowerCase()}` : "verdict"}>{verdict(b.verdict)}</span> on{" "}
          <SnapshotLink n={b.snapshot} />
        </>
      }
      at={b.submitted_at}
    >
      <Show when={b.comment}>
        {(comment) => (
          <div class="body">
            <Markdown source={comment().body} />
          </div>
        )}
      </Show>
      <For each={props.started}>{(t) => <ThreadView thread={t} />}</For>
    </TimelineCard>
  );
}

function ReviewCommentItem(props: { comment: A.ReviewComment }) {
  return (
    <TimelineCard author={props.comment.author} head="commented" at={props.comment.created_at}>
      <div class="body">
        <Markdown source={props.comment.body} />
      </div>
    </TimelineCard>
  );
}

function ThreadView(props: { thread: A.Thread }) {
  const { review, drafting } = useReview();
  const t = props.thread;
  const href = () =>
    links.files(review().id, ownRange(snapshot(review(), t.snapshot))) +
    links.anchor({ path: t.path, line: { side: t.side, line: t.line_start } });
  return (
    <div class="thread" classList={{ "thread-collapsed": isCollapsed(t) }}>
      <div class="thread-head">
        <ThreadCollapseButton thread={t} />
        <Link href={href()} class="thread-path-link">
          <ThreadPath of={t} />
        </Link>
        <span class="thread-head-end">
          <ThreadNumber n={t.n} />
          <AnchorPill anchor={t.anchor} />
          <ThreadStatePill state={t.state} />
        </span>
      </div>
      <Show when={!isCollapsed(t)}>
        <Quoted of={t} snapshot={t.snapshot} />
        <Comments comments={t.comments} />
        <ThreadFooter thread={t} drafting={drafting()} />
      </Show>
    </div>
  );
}
