import { createResource, For, Show } from "solid-js";
import { A as Link, useSearchParams } from "@solidjs/router";
import * as A from "../api";
import * as client from "../lib/client";
import { CommentIcon } from "../ui/icons";
import { lastEvent } from "../lib/live";
import * as format from "../lib/format";
import * as links from "../lib/links";
import { AuthorName, BaseBranch, BranchLink, LoadError, PullRequestLink, ReviewStateIcon } from "../ui/ui";

const kinds: A.ReviewStateKind[] = [{ kind: "Open" }, { kind: "Approved" }, { kind: "Closed" }];

const inState = (rs: A.ReviewSummary[], state: A.ReviewStateKind) => rs.filter((r) => r.state.kind === state.kind);

/** The state the list shows, from `?state=`; open when it's absent or not a state. */
function shownState(param: string | string[] | undefined): A.ReviewStateKind {
  if (typeof param !== "string") return { kind: "Open" };
  try {
    return A.readReviewStateKind(param);
  } catch {
    return { kind: "Open" };
  }
}

export function ReviewList() {
  const [search] = useSearchParams();
  const state = () => shownState(search.state);
  const [reviews] = createResource(
    () => ({ seq: lastEvent()?.seq }),
    () => client.reviews(),
  );
  return (
    <main class="page">
      <header class="review-list-header">
        <h1 class="page-title">Reviews</h1>
        <Link href={links.branches} class="button button-primary">
          Request review
        </Link>
      </header>
      <LoadError error={reviews.error} />
      <Show when={reviews.latest}>
        {(rs) => (
          <section class="box">
            <div class="box-head review-counts">
              <For each={kinds}>
                {(k) => (
                  <Link
                    href={`?state=${A.writeReviewStateKind(k)}`}
                    classList={{ selected: k.kind === state().kind }}
                  >
                    <ReviewStateIcon state={k} /> {inState(rs(), k).length} {format.reviewState(k)}
                  </Link>
                )}
              </For>
            </div>
            <Show
              when={rs().length > 0}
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
                  each={inState(rs(), state())}
                  fallback={
                    <li class="muted">No {format.reviewState(state()).toLowerCase()} reviews.</li>
                  }
                >
                  {(r) => <ReviewRow review={r} />}
                </For>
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
        <Link href={links.review(r().id)} class="review-title">
          {r().title}
        </Link>
        <div class="meta">
          #{r().id} by <AuthorName author={r().author} /> · <BranchLink name={r().branch} /> into{" "}
          <BaseBranch review={r()} /> · patchset {r().latest_patchset}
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
