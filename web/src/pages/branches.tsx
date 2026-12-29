import { createResource, For, Show } from "solid-js";
import { A as Link, useParams, useSearchParams } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { CommitList } from "../review/commits";
import { BranchIcon } from "../ui/icons";
import { lastEvent } from "../lib/live";
import * as links from "../lib/links";
import { RequestReview } from "./request";
import { shownAfter } from "./listing";
import { requestable } from "./requestable";
import { Ago, CopyableBranch, CopyableCommit, CopyButton, LoadError, PageLinks } from "../ui/ui";

/** Reloads when anything happens in the repository, as a review's branch moving does. */
const changed = () => ({ seq: lastEvent()?.seq });

export function BranchesPage() {
  const [search] = useSearchParams();
  const after = () => shownAfter(search.after);
  const firstPage = () => (after() === undefined ? undefined : links.branches);
  const [page] = createResource(
    () => ({ ...changed(), after: after() }),
    ({ after }) => client.branches(after),
  );
  return (
    <main class="page">
      <h1 class="page-title">Branches</h1>
      <LoadError error={page.error} />
      <Show when={page.error}>
        <PageLinks first={firstPage()} />
      </Show>
      <Show when={!page.error && page.latest}>
        {(p) => (
          <>
            <ul class="box branch-list">
              <For each={p().branches}>{(b) => <BranchRow branch={b} />}</For>
            </ul>
            <PageLinks
              first={firstPage()}
              next={p().next === undefined ? undefined : `${links.branches}${client.queryOf({ after: p().next })}`}
            />
          </>
        )}
      </Show>
    </main>
  );
}

function BranchRow(props: { branch: A.Branch }) {
  const b = () => props.branch;
  return (
    <li>
      <div class="branch-main">
        <CopyableBranch name={b().name} />
        <div class="meta">
          <Link href={links.commit(b().head.oid)} class="branch-commit">
            {b().head.subject}
          </Link>{" "}
          · {b().head.author} committed <Ago time={b().head.authored_at} />
        </div>
      </div>
      <Show when={b().compared}>{(c) => <AheadBehind compared={c()} />}</Show>
      <span class="branch-review">
        <Show when={b().review}>{(id) => <Link href={links.review(id())}>Review #{id()}</Link>}</Show>
        <Show when={requestable(b())}>
          <Link href={links.requestReview(b().name)} class="button button-small">
            Request review
          </Link>
        </Show>
      </span>
    </li>
  );
}

/** Commits behind and ahead of the base, as GitHub draws them: two bars from a middle line. */
function AheadBehind(props: { compared: A.BranchComparison }) {
  const c = () => props.compared;
  const width = (n: number) => `${Math.min(100, Math.log2(n + 1) * 14)}%`;
  return (
    <span class="ahead-behind" title={`${c().behind} behind and ${c().ahead} ahead of ${c().base}`}>
      <span class="behind">
        <span class="count">{c().behind}</span>
        <span class="bar" style={{ width: width(c().behind) }} />
      </span>
      <span class="ahead">
        <span class="bar" style={{ width: width(c().ahead) }} />
        <span class="count">{c().ahead}</span>
      </span>
    </span>
  );
}

export function BranchPage() {
  const params = useParams();
  const [branch] = createResource(
    () => ({ name: params.name, ...changed() }),
    ({ name }) => {
      if (name === undefined) throw new Error("no branch named in the URL");
      return client.branch(name);
    },
  );
  return (
    <main class="page">
      <LoadError error={branch.error} />
      <Show when={!branch.error && branch.latest}>{(b) => <BranchDetail branch={b()} />}</Show>
    </main>
  );
}

function BranchDetail(props: { branch: A.BranchDetail }) {
  const b = () => props.branch;
  return (
    <>
      <header class="branch-header">
        <h1 class="page-title">
          <BranchIcon /> {b().name}
          <CopyButton text={b().name} title="Copy the branch name" />
        </h1>
        <div class="meta">
          <Show
            when={b().compared}
            fallback={<>Its base branch doesn't exist, so there is nothing to compare it with.</>}
          >
            {(c) => (
              <>
                {c().ahead} {c().ahead === 1 ? "commit" : "commits"} ahead of and {c().behind} behind{" "}
                <CopyableBranch name={c().base} />
              </>
            )}
          </Show>
          {" · head "}
          <CopyableCommit oid={b().head.oid} />
          <Show when={b().review}>
            {(id) => (
              <>
                {" · "}
                <Link href={links.review(id())}>Review #{id()}</Link>
              </>
            )}
          </Show>
        </div>
      </header>
      <Show when={b().review} fallback={<RequestReview branch={b()} />}>
        {(id) => (
          <div class="request-review">
            <div class="box request-compare">
              <span>This branch is under review.</span>
              <Link href={links.review(id())} class="button button-primary request-open">
                View review #{id()}
              </Link>
            </div>
          </div>
        )}
      </Show>
      <Show when={b().commits}>
        {(cs) => (
          <Show when={cs().length > 0} fallback={<p class="muted">No commits that aren't on its base.</p>}>
            <CommitList commits={cs()} href={(c) => links.commit(c.oid)} />
          </Show>
        )}
      </Show>
    </>
  );
}
