import { createResource, For, Show } from "solid-js";
import { A as Link } from "@solidjs/router";
import type * as A from "./api";
import * as client from "./client";
import { CommentIcon } from "./icons";
import { lastEvent } from "./live";
import { AuthorName, BranchLink, ReviewStateIcon } from "./ui";

const count = (rs: A.ReviewSummary[], kind: A.ReviewStateKind["kind"]) => rs.filter((r) => r.state.kind === kind).length;

export function ReviewList() {
  const [reviews] = createResource(
    () => ({ seq: lastEvent()?.seq }),
    () => client.reviews(),
  );
  return (
    <main class="page">
      <h1 class="page-title">Reviews</h1>
      <Show when={reviews.error}>
        <p class="error">{String(reviews.error)}</p>
      </Show>
      <Show when={reviews.latest}>
        {(rs) => (
          <section class="box">
            <div class="box-head review-counts">
              <span class="count-open">
                <ReviewStateIcon state={{ kind: "Open" }} /> {count(rs(), "Open")} Open
              </span>
              <span>
                <ReviewStateIcon state={{ kind: "Approved" }} /> {count(rs(), "Approved")} Approved
              </span>
              <span>
                <ReviewStateIcon state={{ kind: "Closed" }} /> {count(rs(), "Closed")} Closed
              </span>
            </div>
            <Show
              when={rs().length > 0}
              fallback={
                <div class="blank">
                  <h2>No reviews yet</h2>
                  <p class="muted">
                    An agent starts one with <code>git nit request</code>.
                  </p>
                </div>
              }
            >
              <ul class="review-list">
                <For each={rs()}>{(r) => <ReviewRow review={r} />}</For>
              </ul>
            </Show>
          </section>
        )}
      </Show>
    </main>
  );
}

function ReviewRow(props: { review: A.ReviewSummary }) {
  const r = () => props.review;
  return (
    <li>
      <ReviewStateIcon state={r().state} class={`state-icon state-${r().state.kind.toLowerCase()}`} />
      <div class="review-list-main">
        <Link href={`/reviews/${r().id}`} class="review-title">
          {r().title}
        </Link>
        <div class="meta">
          #{r().id} by <AuthorName author={r().author} /> · <BranchLink name={r().branch} /> into <BranchLink name={r().base} /> · revision{" "}
          {r().latest_revision}
        </div>
      </div>
      <div class="counts">
        <Show when={r().open_threads > 0}>
          <span class="count-open" title="open threads">
            <CommentIcon /> {r().open_threads} open
          </span>
        </Show>
        <Show when={r().addressed_threads > 0}>
          <span class="count-addressed" title="addressed threads">
            <CommentIcon /> {r().addressed_threads} addressed
          </span>
        </Show>
      </div>
    </li>
  );
}
