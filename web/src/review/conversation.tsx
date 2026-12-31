import { createMemo, Show, type JSX, type ParentProps } from "solid-js";
import { A as Link } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { isCollapsed } from "../threads/collapsed-threads";
import { ago, fullTime, verdict } from "../lib/format";
import { ClosedIcon, CommitIcon } from "../ui/icons";
import { keptSignals } from "../lib/kept-signals";
import * as links from "../lib/links";
import { Markdown } from "../code/markdown";
import { ownRange, pushedRange, patchset } from "./patchsets";
import { useAction } from "../lib/action";
import { AnchorPill, Comments, ThreadCollapseButton, ThreadNumber, ThreadPath } from "../threads/comments";
import { reviewing, written, type Drafting } from "../threads/draft";
import { MarkdownEditor } from "../threads/editor";
import { Quoted } from "../threads/quoted";
import { ThreadFooter } from "../threads/thread-footer";
import { itemKey, timeline, type Item } from "./timeline";
import { Keyed } from "../ui/keyed";
import { ActionError, AuthorAvatar, AuthorName, CommitLink, ThreadStatePill } from "../ui/ui";
import { useReview } from "./review-data";
import { Sidebar } from "./sidebar";
import { UnsubmittedDraft } from "./unsubmitted";

/** The text of each review's comment box. */
const reviewCommentTexts = keptSignals("");

export function Conversation() {
  const { review, drafting, unsubmitted } = useReview();
  const r = review;
  const openedAt = () => r().pull_request?.created_at ?? r().patchsets[0]?.seen_at;
  return (
    <div class="conversation">
      <div class="timeline">
        <TimelineCard author={r().author} head={<>opened this {r().pull_request ? "pull request" : "review"}</>} at={openedAt()}>
          <Show when={r().body} fallback={<p class="muted body">No description provided.</p>}>
            {(body) => (
              <div class="body">
                <Markdown source={body()} />
              </div>
            )}
          </Show>
        </TimelineCard>
        <Keyed each={timeline(r())} by={itemKey}>
          {(item) => <TimelineItem item={item()} author={r().author} />}
        </Keyed>
        <Show when={unsubmitted()}>{(d) => <UnsubmittedDraft draft={d()} />}</Show>
        <Show when={r().pull_request === undefined && drafting()}>{(d) => <ReviewCommentBox drafting={d()} />}</Show>
        <Show when={r().valid_transitions.some((m) => m.kind === "Closed")}>
          <CloseReview review={r().id} />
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

/** Closes the review; the page shows it closed when the event arrives. */
function CloseReview(props: { review: A.ReviewId }) {
  const action = useAction();
  const close = () =>
    void action.run(async () => {
      await client.patchReview(props.review, { state: { kind: "Closed" } });
    });
  return (
    <div class="review-close">
      <ActionError error={action.error()} />
      <button class="button" disabled={action.busy()} onClick={close}>
        <ClosedIcon class="state-icon state-closed" /> Close review
      </button>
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
  switch (props.item.kind) {
    case "patchset":
      return <PatchsetItem patchset={props.item.patchset} author={props.author} />;
    case "batch":
      return <BatchItem batch={props.item.batch} started={props.item.started} />;
    case "comment":
      return <ReviewCommentItem comment={props.item.comment} />;
    case "closed":
      return <ClosedItem closed={props.item.closed} />;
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
        <When at={c.at} />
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
        <Show
          when={v.n === 1 && review().pull_request}
          fallback={<><b><AuthorName author={props.author} /></b> {v.n === 1 ? "started" : "pushed"}</>}
        >
          git-nit first saw
        </Show>{" "}
        <Link href={href()}>patchset {v.n}</Link>{" "}
        <CommitLink oid={v.head} />
        <span class="muted"> on </span>
        <CommitLink oid={v.base} />
        <When at={v.seen_at} />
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
  const b = () => props.batch;
  return (
    <TimelineCard
      author={b().author}
      class={`card-${b().verdict.kind.toLowerCase()}`}
      head={
        <>
          <span class={`verdict verdict-${b().verdict.kind.toLowerCase()}`}>
            {b().dismissed ? "left a review that was dismissed" : verdict(b().verdict)}
          </span>
          <Show when={b().patchset}>
            {(n) => (
              <>
                {" "}
                on <PatchsetLink n={n()} />
              </>
            )}
          </Show>
        </>
      }
      at={b().submitted_at}
    >
      <Show when={b().comment}>
        {(comment) => (
          <div class="body">
            <Markdown source={comment().body} />
          </div>
        )}
      </Show>
      <Keyed each={props.started} by={(t) => `${t.review} ${t.n}`}>
        {(t) => <ThreadView thread={t()} />}
      </Keyed>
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
  const t = () => props.thread;
  /** A thread from a forge can be on a commit that is no patchset, which has only its own page. */
  const href = () => {
    const { patchset: n, commit, path, side, line_start } = t();
    return n === undefined
      ? links.commit(commit)
      : links.files(review().id, ownRange(patchset(review(), n))) + links.anchor({ path, line: { side, line: line_start } });
  };
  return (
    <div class="thread" classList={{ "thread-collapsed": isCollapsed(t()) }}>
      <div class="thread-head">
        <ThreadCollapseButton thread={t()} />
        <Link href={href()} class="thread-path-link">
          <ThreadPath of={t()} />
        </Link>
        <span class="thread-head-end">
          <ThreadNumber n={t().n} />
          <AnchorPill anchor={t().anchor} />
          <ThreadStatePill state={t().state} />
        </span>
      </div>
      <Show when={!isCollapsed(t())}>
        <Quoted of={t()} patchset={t().patchset} />
        <Comments comments={t().comments} />
        <ThreadFooter thread={t()} drafting={drafting()} />
      </Show>
    </div>
  );
}
