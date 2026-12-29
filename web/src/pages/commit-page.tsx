import { createMemo, createResource, For, Show } from "solid-js";
import { useParams } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { parse } from "../code/diffs";
import { DiffView } from "../diff/diff-view";
import * as links from "../lib/links";
import { Ago, Avatar, CommitBody, CopyableCommit, CopyButton, LoadError } from "../ui/ui";

/** A commit of the repository: its message, author, parents and changes. */
export function CommitPage() {
  const params = useParams();
  const [commit] = createResource(() => params.oid, client.commit);
  return (
    <main class="page">
      <LoadError error={commit.error} />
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
            <CommitBody body={c().body} />
          </Show>
        </div>
        <div class="box-foot commit-header-meta">
          <span class="meta">
            <Avatar name={c().author} size={20} /> <b>{c().author}</b> committed{" "}
            <Ago time={c().authored_at} />
          </span>
          <span class="commit-ids">
            <Show when={c().parents.length > 0} fallback={<span class="muted">No parents</span>}>
              <span class="muted">{c().parents.length === 1 ? "1 parent" : `${c().parents.length} parents`}</span>
              <For each={c().parents}>
                {(p) => (
                  <CopyableCommit oid={p} />
                )}
              </For>
            </Show>
            <span class="muted">commit</span>
            <code class="oid">{c().oid}</code>
            <CopyButton text={c().oid} title="Copy the full id" />
          </span>
        </div>
      </header>
      <Show when={range()} fallback={<p class="muted">A root commit: there is nothing to compare it with.</p>}>
        <LoadError error={diff.error} />
        <Show when={shown()}>{(s) => <DiffView files={s().files} range={s().range} of={links.rangeParam(s().range)} threads={[]} />}</Show>
      </Show>
    </>
  );
}
