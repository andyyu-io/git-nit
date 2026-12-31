import { createResource, For, Show } from "solid-js";
import { A as Link, useNavigate, useSearchParams } from "@solidjs/router";
import * as A from "../api";
import * as client from "../lib/client";
import { CommentIcon } from "../ui/icons";
import { lastEvent } from "../lib/live";
import * as format from "../lib/format";
import * as links from "../lib/links";
import { orders, reviewsHref, shownReviews } from "./listing";
import { Ago, AuthorName, BaseBranch, BranchLink, LoadError, PageLinks, PullRequestLink, ReviewStateIcon } from "../ui/ui";

const kinds: A.ReviewStateKind[] = [{ kind: "Open" }, { kind: "Approved" }, { kind: "Closed" }];

function countIn(counts: A.ReviewCounts, state: A.ReviewStateKind): number {
  switch (state.kind) {
    case "Open":
      return counts.open_;
    case "Approved":
      return counts.approved;
    case "Closed":
      return counts.closed;
  }
}

const total = (counts: A.ReviewCounts) => kinds.reduce((sum, k) => sum + countIn(counts, k), 0);

export function ReviewList() {
  const [search] = useSearchParams();
  const shown = () => shownReviews(search);
  const [page] = createResource(
    () => ({ seq: lastEvent()?.seq, query: shown() }),
    ({ query }) => client.reviews(query),
  );
  const [counts] = createResource(
    () => ({ seq: lastEvent()?.seq }),
    () => client.reviewCounts(),
  );
  const firstPage = () =>
    shown().after === undefined ? undefined : reviewsHref({ ...shown(), after: undefined });
  const loadedCounts = () => (counts.error ? undefined : counts.latest);
  const noneYet = () => {
    const c = loadedCounts();
    return c !== undefined && total(c) === 0;
  };
  return (
    <main class="page">
      <header class="review-list-header">
        <h1 class="page-title">Reviews</h1>
        <Link href={links.branches} class="button button-primary">
          Request review
        </Link>
      </header>
      <LoadError error={page.error} />
      <LoadError error={counts.error} />
      <Show when={page.error}>
        <PageLinks first={firstPage()} />
      </Show>
      <Show when={!page.error && page.latest}>
        {(p) => (
          <>
            <section class="box">
              <div class="box-head review-counts">
                <For each={kinds}>
                  {(k) => (
                    <Link
                      href={reviewsHref({ state: k, order: shown().order })}
                      classList={{ selected: k.kind === shown().state.kind }}
                    >
                      <ReviewStateIcon state={k} /> <Show when={loadedCounts()}>{(c) => countIn(c(), k)}</Show>{" "}
                      {format.reviewState(k)}
                    </Link>
                  )}
                </For>
                <OrderPicker shown={shown()} />
              </div>
              <Show
                when={!noneYet()}
                fallback={
                  <div class="blank">
                    <h2>No reviews yet</h2>
                    <p class="muted">
                      Request one from <Link href={links.branches}>a branch</Link>, yours or an agent's. An agent starts one with{" "}
                      <code>git nit review request</code>.
                    </p>
                  </div>
                }
              >
                <ul class="review-list">
                  <For
                    each={p().reviews}
                    fallback={
                      <li class="muted">No {format.reviewState(shown().state).toLowerCase()} reviews.</li>
                    }
                  >
                    {(r) => <ReviewRow review={r} sort={shown().order.sort} />}
                  </For>
                </ul>
              </Show>
            </section>
            <PageLinks
              first={firstPage()}
              next={p().next === undefined ? undefined : reviewsHref({ ...shown(), after: p().next })}
            />
          </>
        )}
      </Show>
    </main>
  );
}

function OrderPicker(props: { shown: client.ReviewQuery }) {
  const navigate = useNavigate();
  const isShown = (order: client.ReviewOrder) =>
    order.sort === props.shown.order.sort && order.direction === props.shown.order.direction;
  return (
    <select
      class="review-order"
      aria-label="Order"
      onChange={(e) =>
        navigate(reviewsHref({ state: props.shown.state, order: orders[e.currentTarget.selectedIndex]!.order }))
      }
    >
      <For each={orders}>{({ label, order }) => <option selected={isShown(order)}>{label}</option>}</For>
    </select>
  );
}

/** When what the list is ordered by happened. */
function OrderedAt(props: { review: A.ReviewSummary; sort: client.ReviewOrder["sort"] }) {
  return (
    <Show when={props.sort === "updated"} fallback={<>requested <Ago time={props.review.created_at} /></>}>
      updated <Ago time={props.review.updated_at} />
    </Show>
  );
}

function ReviewRow(props: { review: A.ReviewSummary; sort: client.ReviewOrder["sort"] }) {
  const r = () => props.review;
  return (
    <li>
      <ReviewStateIcon state={r().state} class={`state-icon state-${r().state.kind.toLowerCase()}`} />
      <div class="review-list-main">
        <Link href={links.review(r().id)} class="review-title">
          {r().title}
        </Link>
        <div class="meta">
          #{r().id} by <AuthorName author={r().author} /> · <BranchLink name={r().branch} /> into{" "}
          <BaseBranch review={r()} /> · patchset {r().latest_patchset} ·{" "}
          <OrderedAt review={r()} sort={props.sort} />
          <Show when={r().pull_request}>
            {(p) => (
              <>
                {" "}
                · <PullRequestLink pullRequest={p()} />
              </>
            )}
          </Show>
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
