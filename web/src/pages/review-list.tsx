import { createResource, For, Show } from "solid-js";
import { A as Link, useNavigate, useSearchParams } from "@solidjs/router";
import * as A from "../api";
import * as client from "../lib/client";
import { CommentIcon } from "../ui/icons";
import { lastEvent } from "../lib/live";
import * as format from "../lib/format";
import * as links from "../lib/links";
import { orders, reviewsHref, shownReviews } from "./listing";
import { Ago, AuthorName, BranchLink, LoadError, PageLinks, ReviewStateIcon, VerdictPill } from "../ui/ui";

const kinds: A.ReviewStateKind[] = [{ kind: "Open" }, { kind: "Merged" }, { kind: "Cancelled" }];

const verdictFilters: client.VerdictFilter[] = [{ kind: "None" }, { kind: "Approve" }, { kind: "Request_changes" }];

function verdictFilter(v: client.VerdictFilter): string {
  switch (v.kind) {
    case "None":
      return "No verdict yet";
    case "Approve":
    case "Request_changes":
      return format.latestVerdict(v);
  }
}

function countIn(counts: A.ReviewCounts, state: A.ReviewStateKind): number {
  switch (state.kind) {
    case "Open":
      return counts.open_;
    case "Merged":
      return counts.merged;
    case "Cancelled":
      return counts.cancelled;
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
                      href={reviewsHref({ ...shown(), state: k, after: undefined })}
                      classList={{ selected: k.kind === shown().state.kind }}
                    >
                      <ReviewStateIcon state={k} /> <Show when={loadedCounts()}>{(c) => countIn(c(), k)}</Show>{" "}
                      {format.reviewState(k)}
                    </Link>
                  )}
                </For>
                <VerdictPicker shown={shown()} />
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
                      <li class="muted">
                        No {format.reviewState(shown().state).toLowerCase()} reviews
                        <Show when={shown().verdict}>{(v) => <> with “{verdictFilter(v())}”</>}</Show>.
                      </li>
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

function VerdictPicker(props: { shown: client.ReviewQuery }) {
  const navigate = useNavigate();
  return (
    <select
      class="review-filter review-verdict"
      aria-label="Latest verdict"
      onChange={(e) =>
        navigate(reviewsHref({ ...props.shown, verdict: verdictFilters[e.currentTarget.selectedIndex - 1], after: undefined }))
      }
    >
      <option selected={props.shown.verdict === undefined}>Any verdict</option>
      <For each={verdictFilters}>
        {(v) => <option selected={v.kind === props.shown.verdict?.kind}>{verdictFilter(v)}</option>}
      </For>
    </select>
  );
}

function OrderPicker(props: { shown: client.ReviewQuery }) {
  const navigate = useNavigate();
  const isShown = (order: client.ReviewOrder) =>
    order.sort === props.shown.order.sort && order.direction === props.shown.order.direction;
  return (
    <select
      class="review-filter"
      aria-label="Order"
      onChange={(e) =>
        navigate(reviewsHref({ ...props.shown, order: orders[e.currentTarget.selectedIndex]!.order, after: undefined }))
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
  const state = () => format.stateKind(r().state);
  return (
    <li>
      <ReviewStateIcon state={state()} class={`state-icon state-${state().kind.toLowerCase()}`} />
      <div class="review-list-main">
        <Link href={links.review(r().id)} class="review-title">
          {r().title}
        </Link>{" "}
        <Show when={r().latest_verdict}>{(v) => <VerdictPill verdict={v()} />}</Show>
        <div class="meta">
          #{r().id} by <AuthorName author={r().author} /> · <BranchLink name={r().branch} /> into <BranchLink name={r().base} /> · snapshot{" "}
          {r().latest_snapshot} · <OrderedAt review={r()} sort={props.sort} />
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
