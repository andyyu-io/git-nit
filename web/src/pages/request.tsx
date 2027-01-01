import { createResource, createSignal, For, Show } from "solid-js";
import { A as Link, useNavigate, useSearchParams } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { MarkdownEditor } from "../threads/editor";
import * as links from "../lib/links";
import { me } from "../lib/me";
import { useAction } from "../lib/action";
import { ActionError, AuthorAvatar, AuthorName, BranchLink, RadioOption } from "../ui/ui";

/** Who a review is requested by: you, or an agent you request it for. */
type Requester = "me" | "agent";

/** What GitHub fills in for a new pull request: one commit's message, or else
    the branch's name. */
function defaults(b: A.BranchDetail): { title: string; body: string } {
  const cs = b.commits ?? [];
  const only = cs.length === 1 ? cs[0] : undefined;
  return only ? { title: only.subject, body: only.body } : { title: b.name, body: "" };
}

/** The author to request as, unless it's you, as whom the server does. */
function author(requester: Requester, agentName: string): A.Author | undefined {
  switch (requester) {
    case "me":
      return undefined;
    case "agent":
      return { name: agentName.trim(), kind: { kind: "Agent" } };
  }
}

/** The "Request review" form on a branch without an open review, as GitHub's
    "Open a pull request". It's open when the URL says so, so that other pages
    can link to it. */
export function RequestReview(props: { branch: A.BranchDetail }) {
  const b = () => props.branch;
  const navigate = useNavigate();
  const [branches] = createResource(() => client.allBranches());
  const [authors] = createResource(() => client.authors());
  const agents = () => (authors() ?? []).filter((a) => a.kind.kind === "Agent").map((a) => a.name);
  const bases = () => (branches() ?? []).map((x) => x.name).filter((n) => n !== b().name);
  const initial = defaults(b());
  const [search] = useSearchParams();
  const open = () => links.requestOpen(search.request);
  const [base, setBase] = createSignal(b().compared?.base ?? "");
  const [title, setTitle] = createSignal(initial.title);
  const [body, setBody] = createSignal(initial.body);
  const [requester, setRequester] = createSignal<Requester>("me");
  const [agentName, setAgentName] = createSignal("");
  const action = useAction();
  const ready = () =>
    title().trim() !== "" && base() !== "" && (requester() === "me" || agentName().trim() !== "");
  const submit = () =>
    void action.run(async () => {
      const review = await client.requestReview({
        title: title().trim(),
        body: body(),
        branch: b().name,
        base: base(),
        author: author(requester(), agentName()),
      });
      navigate(links.review(review.id));
    });
  return (
    <div class="request-review">
      <div class="box request-compare">
        <label class="request-base">
          base:
          <select onChange={(e) => setBase(e.currentTarget.value)}>
            <Show when={base() === ""}>
              <option value="" disabled selected>
                Choose a branch
              </option>
            </Show>
            <For each={bases()}>
              {(n) => (
                <option value={n} selected={n === base()}>
                  {n}
                </option>
              )}
            </For>
          </select>
        </label>
        <span class="muted">←</span>
        <span>
          compare: <BranchLink name={b().name} />
        </span>
        <Show when={!open()}>
          <Link href={links.requestReview(b().name)} class="button button-primary request-open">
            Request review
          </Link>
        </Show>
      </div>
      <Show when={open()}>
        <div class="box request-form">
          <div class="request-title">Request a review</div>
          <input
            class="request-input"
            placeholder="Title"
            value={title()}
            onInput={(e) => setTitle(e.currentTarget.value)}
          />
          <MarkdownEditor
            class="composer-text request-body"
            placeholder="Add a description, in markdown"
            value={body()}
            onInput={setBody}
          />
          <fieldset class="request-author">
            <legend>Requested by</legend>
            <RadioOption
              name="requester"
              checked={requester() === "me"}
              choose={() => setRequester("me")}
              help="You, for others to review"
            >
              <span class="request-me">
                <AuthorAvatar author={me()} size={20} />
                <b>
                  <AuthorName author={me()} />
                </b>
              </span>
            </RadioOption>
            <RadioOption
              name="requester"
              checked={requester() === "agent"}
              choose={() => setRequester("agent")}
              help="On an agent's behalf, for you to review"
            >
              <b>An agent</b>
            </RadioOption>
            <Show when={requester() === "agent"}>
              <input
                class="request-input request-agent"
                placeholder="The agent's name"
                list="known-agents"
                value={agentName()}
                onInput={(e) => setAgentName(e.currentTarget.value)}
              />
              <datalist id="known-agents">
                <For each={agents()}>{(n) => <option value={n} />}</For>
              </datalist>
            </Show>
          </fieldset>
          <ActionError error={action.error()} />
          <div class="composer-actions">
            <button class="button" onClick={() => navigate(links.branch(b().name), { replace: true })}>
              Cancel
            </button>
            <button class="button button-primary" disabled={!ready() || action.busy()} onClick={submit}>
              Request review
            </button>
          </div>
        </div>
      </Show>
    </div>
  );
}
