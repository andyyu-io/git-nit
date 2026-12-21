import { createSignal, For, Show } from "solid-js";
import type * as A from "./api";
import { ago, day, fullTime, shortOid } from "./format";
import { CommitIcon, CopyIcon } from "./icons";
import { useReview } from "./review-page";
import { Avatar } from "./ui";

type Day = { day: string; commits: A.Commit[] };

function byDay(cs: A.Commit[]): Day[] {
  const days: Day[] = [];
  for (const c of cs) {
    const d = day(c.authored_at);
    const last = days[days.length - 1];
    if (last && last.day === d) last.commits.push(c);
    else days.push({ day: d, commits: [c] });
  }
  return days;
}

export function Commits() {
  const { commits } = useReview();
  return (
    <>
      <Show when={commits.error}>
        <p class="error">{String(commits.error)}</p>
      </Show>
      <Show when={commits.latest}>
        {(cs) => (
          <div class="commit-days">
            <For each={byDay(cs())}>
              {(d) => (
                <section class="commit-day">
                  <h3 class="commit-day-head">
                    <span class="event-badge">
                      <CommitIcon />
                    </span>
                    Commits on {d.day}
                  </h3>
                  <ul class="box commit-list">
                    <For each={d.commits}>{(c) => <CommitRow commit={c} />}</For>
                  </ul>
                </section>
              )}
            </For>
          </div>
        )}
      </Show>
    </>
  );
}

function CommitRow(props: { commit: A.Commit }) {
  const c = props.commit;
  const [open, setOpen] = createSignal(false);
  const [copied, setCopied] = createSignal(false);
  const copy = async () => {
    await navigator.clipboard.writeText(c.oid);
    setCopied(true);
    setTimeout(() => setCopied(false), 1200);
  };
  return (
    <li>
      <div class="commit-main">
        <div class="commit-subject">
          {c.subject}
          <Show when={c.body}>
            <button class="ellipsis" onClick={() => setOpen(!open())} title="Show the message">
              …
            </button>
          </Show>
        </div>
        <Show when={open()}>
          <pre class="commit-body">{c.body}</pre>
        </Show>
        <div class="meta">
          <Avatar name={c.author} size={18} /> <b>{c.author}</b> committed{" "}
          <span title={fullTime(c.authored_at)}>{ago(c.authored_at)}</span>
        </div>
      </div>
      <div class="oid-group">
        <code class="oid">{shortOid(c.oid)}</code>
        <button class="icon-button" onClick={copy} title={copied() ? "Copied" : "Copy the full id"}>
          <CopyIcon />
        </button>
      </div>
    </li>
  );
}
