import { createMemo, createResource, For, Show } from "solid-js";
import { A as Link, useParams } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { parse } from "../code/diffs";
import { DiffView } from "../diff/diff-view";
import { ago, fullTime, shortOid } from "../lib/format";
import * as links from "../lib/links";
import { Avatar, Message } from "../ui/ui";

/** A commit of the repository: its message, author, parents and changes. */
export function CommitPage() {
  const params = useParams();
  const [commit] = createResource(() => params.oid, client.commit);
  return (
    <main class="page">
      <Show when={commit.error}>
        <p class="error">
          <Message text={String(commit.error)} />
        </p>
      </Show>
      <Show when={!commit.error && commit.latest}>{(c) => <Loaded commit={c()} />}</Show>
    </main>
  );
}

function Loaded(props: { commit: A.Commit }) {
  const c = () => props.commit;
  const range = () => links.commitRange(c());
  const [diff] = createResource(range, (r) => client.diff(r.from, r.to));
  const shown = createMemo(() => {
    const d = diff.latest;
    return d && { files: parse(d), range: links.diffRange(d) };
  });
  return (
    <>
      <header class="box commit-header">
        <div class="commit-header-message">
          <h1>{c().subject}</h1>
          <Show when={c().body}>
            <pre class="commit-body">{c().body}</pre>
          </Show>
        </div>
        <div class="box-foot commit-header-meta">
          <span class="meta">
            <Avatar name={c().author} size={20} /> <b>{c().author}</b> committed{" "}
            <span title={fullTime(c().authored_at)}>{ago(c().authored_at)}</span>
          </span>
          <span class="commit-ids">
            <Show when={c().parents.length > 0} fallback={<span class="muted">No parents</span>}>
              <span class="muted">{c().parents.length === 1 ? "1 parent" : `${c().parents.length} parents`}</span>
              <For each={c().parents}>
                {(p) => (
                  <Link href={links.commit(p)} class="oid-link">
                    <code class="oid">{shortOid(p)}</code>
                  </Link>
                )}
              </For>
            </Show>
            <span class="muted">commit</span>
            <code class="oid">{c().oid}</code>
          </span>
        </div>
      </header>
      <Show when={range()} fallback={<p class="muted">A root commit: there is nothing to compare it with.</p>}>
        <Show when={diff.error}>
          <p class="error">
            <Message text={String(diff.error)} />
          </p>
        </Show>
        <Show when={shown()}>{(s) => <DiffView files={s().files} range={s().range} threads={[]} />}</Show>
      </Show>
    </>
  );
}
