import { createResource, For, Show } from "solid-js";
import * as client from "./client";
import { ago, shortOid } from "./format";
import { latestRevision, useReview } from "./review-page";

export function Commits() {
  const review = useReview();
  const [commits] = createResource(
    () => {
      const rev = latestRevision(review());
      return { base: rev.base, head: rev.head, key: `${rev.base}..${rev.head}` };
    },
    (rev) => client.commits(rev.base, rev.head),
  );
  return (
    <>
      <Show when={commits.error}>
        <p class="error">{String(commits.error)}</p>
      </Show>
      <Show when={commits.latest}>
        {(cs) => (
          <ul class="commit-list">
            <For each={cs()}>
              {(c) => (
                <li>
                  <div class="commit-main">
                    <div class="commit-subject">{c.subject}</div>
                    <div class="muted">
                      {c.author} · {ago(c.authored_at)}
                    </div>
                  </div>
                  <code class="muted">{shortOid(c.oid)}</code>
                </li>
              )}
            </For>
          </ul>
        )}
      </Show>
    </>
  );
}
