import { Show } from "solid-js";
import { A as Link, useNavigate } from "@solidjs/router";
import { useActions } from "../ui/keymap";
import * as links from "../lib/links";
import { SubmitReview } from "./submit";
import { AuthorName, BranchLink, DiffStat, ReviewStateBadge } from "../ui/ui";
import { useReview } from "./review-data";

export function Header() {
  const { review, commits, files, drafting } = useReview();
  const r = review;
  const base = () => links.review(r().id);
  const navigate = useNavigate();
  useActions({
    Conversation_tab: () => navigate(base()),
    Commits_tab: () => navigate(links.commits(r().id)),
    Files_tab: () => navigate(links.files(r().id)),
  });
  const totals = () => {
    const fs = files();
    return fs && fs.reduce((t, f) => ({ a: t.a + f.additions, d: t.d + f.deletions }), { a: 0, d: 0 });
  };
  return (
    <header class="review-header">
      <h1>
        {r().title} <span class="muted">#{r().id}</span>
      </h1>
      <div class="review-meta">
        <ReviewStateBadge state={r().state} />
        <span>
          <b><AuthorName author={r().author} /></b> wants to merge into{" "}
          <Show when={r().pull_request} fallback={<BranchLink name={r().base} />}>
            <code class="branch">{r().base}</code>
          </Show>{" "}
          from <BranchLink name={r().branch} />
        </span>
        <Show when={r().pull_request}>
          {(p) => (
            <a href={p().url} target="_blank" rel="noreferrer">
              Pull request #{p().number_}
            </a>
          )}
        </Show>
      </div>
      <nav class="tabs">
        <Link href={base()} end activeClass="active">
          Conversation <span class="counter">{r().threads.length}</span>
        </Link>
        <Link href={links.commits(r().id)} activeClass="active">
          Commits <span class="counter">{commits.latest?.length ?? "…"}</span>
        </Link>
        <Link href={links.files(r().id)} activeClass="active">
          Files changed <span class="counter">{files()?.length ?? "…"}</span>
        </Link>
        <span class="tabs-end">
          <Show when={totals()}>{(t) => <DiffStat additions={t().a} deletions={t().d} />}</Show>
          <Show when={drafting()}>{(d) => (
              <SubmitReview
                drafting={d()}
                files={files()}
                verdicts={r().verdicts}
                pullRequest={r().pull_request}
              />
            )}</Show>
        </span>
      </nav>
    </header>
  );
}
