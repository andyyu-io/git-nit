import { createMemo, createSignal, onCleanup, Show } from "solid-js";
import { A as Link, useParams } from "@solidjs/router";
import { followIndex } from "../code/index-follower";
import { followIndexLog, type Sink } from "../code/index-log-follower";
import { IndexMark } from "../code/index-mark";
import { shortOid } from "../lib/format";
import * as links from "../lib/links";
import { Message } from "../ui/ui";

/** About the most characters of a log the page holds: the last ones. */
const maxKept = 512 * 1024;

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
  const runStartedAt = createMemo(() => {
    const s = state();
    return s?.kind === "Indexing" ? s.value.started_at : undefined;
  });
  const output = (<pre class="index-log" />) as HTMLPreElement;
  const { sink, held } = keepEnd(output);
  const progress = followIndexLog(() => params.oid!, runStartedAt, sink);
  const failure = () => {
    const p = progress();
    return p.kind === "failed" ? p.message : undefined;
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
      <Show when={held() === "end"}>
        <p class="index-log-note index-log-cut muted">
          Only the end is shown. All of it is in <code>.git/git-nit-index.log</code>.
        </p>
      </Show>
      {output}
      <Show when={held() === "nothing" && progress().kind !== "failed"}>
        <p class="index-log-note muted">
          {progress().kind === "ended" ? "It printed nothing." : "Nothing printed yet."}
        </p>
      </Show>
      <Show when={failure()}>
        {(message) => (
          <p class="index-log-note muted">
            <Message text={message()} />
          </p>
        )}
      </Show>
    </main>
  );
}

/** What is held of a log. */
type Held = "nothing" | "all" | "end";

/** Adds text to an element and drops the oldest over `maxKept`, staying at the
    end of the page unless scrolled up from it. */
function keepEnd(element: HTMLElement): { sink: Sink; held: () => Held } {
  const [held, setHeld] = createSignal<Held>("nothing");
  let length = 0;
  let frame: number | undefined;
  /** Once a frame, as asking where the page is lays it out. */
  const stayAtEnd = () => {
    if (frame !== undefined || !atEnd()) return;
    frame = requestAnimationFrame(() => {
      frame = undefined;
      window.scrollTo({ top: document.documentElement.scrollHeight });
    });
  };
  onCleanup(() => frame !== undefined && cancelAnimationFrame(frame));
  const add = (text: string) => {
    stayAtEnd();
    element.append(document.createTextNode(text));
    length += text.length;
    setHeld((h) => (h === "nothing" ? "all" : h));
    while (length > maxKept && element.childNodes.length > 1) {
      length -= element.firstChild!.textContent!.length;
      element.firstChild!.remove();
      setHeld("end");
    }
  };
  const clear = () => {
    element.replaceChildren();
    length = 0;
    setHeld("nothing");
  };
  return { sink: { add, clear }, held };
}
