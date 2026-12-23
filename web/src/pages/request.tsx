import { createResource, createSignal, For, Show } from "solid-js";
import { A as Link, useNavigate, useSearchParams } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { MarkdownEditor } from "../threads/editor";
import * as links from "../lib/links";
import { me } from "../lib/me";
import { useAction } from "../threads/threads";
import { AuthorAvatar, AuthorName, BranchLink, Message } from "../ui/ui";

/** Who a review is requested by: you, or an agent you request it for. */
type Requester = { kind: "Me" } | { kind: "Agent"; name: string };

/** What GitHub fills in for a new pull request: one commit's message, or else
    the branch's name. */
function defaults(b: A.BranchDetail): { title: string; body: string } {
  const cs = b.commits ?? [];
  const only = cs.length === 1 ? cs[0] : undefined;
  return only ? { title: only.subject, body: only.body } : { title: b.name, body: "" };
}

function author(r: Requester): A.Author | undefined {
  switch (r.kind) {
    case "Me":
      return undefined;
    case "Agent":
      return { name: r.name.trim(), kind: { kind: "Agent" } };
  }
}

/** The "Request review" form on a branch without a live review, as GitHub's
    "Open a pull request". It's open when the URL says so, so that other pages
    can link to it. */
export function RequestReview(props: { branch: A.BranchDetail }) {
  const b = () => props.branch;
  const navigate = useNavigate();
  const [branches] = createResource(() => client.branches());
  const [authors] = createResource(() => client.authors());
  const agents = () => (authors() ?? []).filter((a) => a.kind.kind === "Agent").map((a) => a.name);
  const bases = () => (branches() ?? []).map((x) => x.name).filter((n) => n !== b().name);
  const initial = defaults(b());
  const [search] = useSearchParams();
  const open = () => links.requestOpen(search.request);
  const [base, setBase] = createSignal(b().compared?.base ?? "");
  const [title, setTitle] = createSignal(initial.title);
  const [body, setBody] = createSignal(initial.body);
  const [requester, setRequester] = createSignal<Requester>({ kind: "Me" });
  const [agentName, setAgentName] = createSignal("");
  const action = useAction();
  const ready = () =>
    title().trim() !== "" && base() !== "" && (requester().kind === "Me" || agentName().trim() !== "");
  const submit = () =>
    void action.run(async () => {
      const review = await client.requestReview({
        title: title().trim(),
        body: body(),
        branch: b().name,
        base: base(),
        author: author(requester()),
      });
      navigate(links.review(review.id));
    });
  const chooseAgent = (name: string) => {
    setAgentName(name);
    setRequester({ kind: "Agent", name });
  };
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
            <label class="verdict-option">
              <input
                type="radio"
                name="requester"
                checked={requester().kind === "Me"}
                onChange={() => setRequester({ kind: "Me" })}
              />
              <span>
                <span class="request-me">
                  <AuthorAvatar author={me()} size={20} />
                  <b>
                    <AuthorName author={me()} />
                  </b>
                </span>
                <span class="muted">You, for others to review</span>
              </span>
            </label>
            <label class="verdict-option">
              <input
                type="radio"
                name="requester"
                checked={requester().kind === "Agent"}
                onChange={() => chooseAgent(agentName())}
              />
              <span>
                <b>An agent</b>
                <span class="muted">On an agent's behalf, for you to review</span>
              </span>
            </label>
            <Show when={requester().kind === "Agent"}>
              <input
                class="request-input request-agent"
                placeholder="The agent's name"
                list="known-agents"
                value={agentName()}
                onInput={(e) => chooseAgent(e.currentTarget.value)}
              />
              <datalist id="known-agents">
                <For each={agents()}>{(n) => <option value={n} />}</For>
              </datalist>
            </Show>
          </fieldset>
          <Show when={action.error()}>{(e) => <div class="composer-error"><Message text={e()} /></div>}</Show>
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
