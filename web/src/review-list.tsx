import { createResource, For, Show } from "solid-js";
import { A as Link } from "@solidjs/router";
import * as client from "./client";
import { reviewState } from "./format";
import { lastEvent } from "./live";

export function ReviewList() {
  const [reviews] = createResource(lastEvent, () => client.reviews());
  return (
    <main class="page">
      <h1>Reviews</h1>
      <Show when={reviews.error}>
        <p class="error">{String(reviews.error)}</p>
      </Show>
      <Show when={reviews()}>
        {(rs) => (
          <Show when={rs().length > 0} fallback={<p class="muted">No reviews yet. An agent starts one with <code>git nit request</code>.</p>}>
            <ul class="review-list">
              <For each={rs()}>
                {(r) => (
                  <li>
                    <span class={`state state-${r.state.kind.toLowerCase()}`}>{reviewState(r.state)}</span>
                    <div class="review-list-main">
                      <Link href={`/reviews/${r.id}`} class="review-title">
                        {r.title}
                      </Link>
                      <div class="muted">
                        #{r.id} by {r.author} · <code>{r.branch}</code> into <code>{r.base}</code>
                      </div>
                    </div>
                    <div class="counts">
                      <span title="open threads">{r.open_threads} open</span>
                      <span title="addressed threads">{r.addressed_threads} addressed</span>
                    </div>
                  </li>
                )}
              </For>
            </ul>
          </Show>
        )}
      </Show>
    </main>
  );
}
