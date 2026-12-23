import { createEffect, createMemo, on, Show } from "solid-js";
import { A as Link, useParams } from "@solidjs/router";
import { followIndex } from "../code/index-follower";
import { followIndexLog } from "../code/index-log-follower";
import { IndexMark } from "../code/index-mark";
import { settled } from "../code/index-state";
import { shortOid } from "../lib/format";
import * as links from "../lib/links";
import { Message } from "../ui/ui";

/** How far from the end of the page still counts as at it. */
const nearEnd = 40;

const atEnd = () => window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - nearEnd;

/** What the index command prints as it indexes a commit. */
export function IndexLogPage() {
  const params = useParams();
  const index = followIndex(() => params.oid!, "follow");
  const state = () => {
    const heard = index();
    return heard?.commit === params.oid ? heard?.state : undefined;
  };
  const mayRun = createMemo(() => {
    const s = state();
    return s === undefined || settled(s) === "not yet";
  });
  const read = followIndexLog(() => params.oid!, mayRun);
  const log = () => {
    const r = read();
    return r?.kind === "log" ? r.log : undefined;
  };
  const error = () => {
    const r = read();
    return r?.kind === "error" ? r.error : undefined;
  };
  return (
    <main class="page">
      <header class="file-page-header">
        <b>Index log</b>
        <span class="muted">
          of{" "}
          <Link href={links.commit(params.oid!)} class="oid-link">
            <code class="oid">{shortOid(params.oid!)}</code>
          </Link>
        </span>
        <IndexMark state={state()} />
      </header>
      <Show when={error()}>
        {(e) => (
          <p class="index-log-note muted">
            <Message text={e().message} />
          </p>
        )}
      </Show>
      <Show when={log()}>{(l) => <Output text={l().text} ended={l().ended} />}</Show>
    </main>
  );
}

/** Stays at the end as lines come, unless scrolled up from it. */
function Output(props: { text: string; ended: boolean }) {
  let output!: HTMLPreElement;
  createEffect(
    on(
      () => props.text,
      (text) => {
        const follow = atEnd();
        output.textContent = text;
        if (follow) window.scrollTo({ top: document.documentElement.scrollHeight });
      },
    ),
  );
  return (
    <>
      <pre ref={output} class="index-log" />
      <Show when={props.text === ""}>
        <p class="index-log-note muted">{props.ended ? "It printed nothing." : "Nothing printed yet."}</p>
      </Show>
    </>
  );
}
