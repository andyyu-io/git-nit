import { For, Show } from "solid-js";
import { A as Link } from "@solidjs/router";
import type * as A from "../api";
import { shortOid } from "../lib/format";
import { BranchIcon } from "../ui/icons";
import * as links from "../lib/links";
import { ownRange } from "./patchsets";
import { Ago, BaseBranch, BranchLink } from "../ui/ui";

export function Sidebar(props: { review: A.ReviewDetail }) {
  const r = () => props.review;
  const threads = (kind: A.ThreadState["kind"]) => r().threads.filter((t) => t.state.kind === kind).length;
  return (
    <aside class="sidebar">
      <section>
        <h3>Branches</h3>
        <div class="side-branch">
          <BranchIcon /> <BranchLink name={r().branch} />
        </div>
        <div class="muted side-into">into</div>
        <div class="side-branch">
          <BranchIcon /> <BaseBranch review={r()} />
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
        <h3>Patchsets</h3>
        <ol class="side-patchsets">
          <For each={[...r().patchsets].reverse()}>
            {(v) => (
              <li>
                <Link
                  href={links.files(r().id, ownRange(v))}
                  class="side-patchset"
                  title={`The changes of patchset ${v.n}`}
                >
                  <span class={v.n === r().latest_patchset ? "patchset-no patchset-latest" : "patchset-no"}>{v.n}</span>
                  <code class="oid">{shortOid(v.head)}</code>
                </Link>
                <Ago time={v.seen_at} class="muted" />
              </li>
            )}
          </For>
        </ol>
      </section>
    </aside>
  );
}
