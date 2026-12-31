import { createSignal, createUniqueId, For, Show, type JSX, type ParentProps } from "solid-js";
import { A as Link } from "@solidjs/router";
import type * as A from "../api";
import { ApprovedIcon, CheckIcon, ChevronIcon, ClosedIcon, CopyIcon, MoreIcon, OpenIcon, RobotIcon } from "./icons";
import { ago, fullTime, reviewState, shortOid, threadState } from "../lib/format";
import * as links from "../lib/links";
import { parts } from "../lib/message";
import { stretches } from "../lib/urls";

/** A message for people, with what it has in backticks drawn as code. */
export function Message(props: { text: string }) {
  return <For each={parts(props.text)}>{(p) => (p.kind === "code" ? <code>{p.text}</code> : p.text)}</For>;
}

function targetOf(to: links.LinkTo): { target?: string; rel?: string } {
  switch (to.kind) {
    case "url":
      return { target: "_blank", rel: "noopener noreferrer" };
    case "file":
      return {};
  }
}

/** A link in a text. One to the web opens in a new tab. Dragging over it selects its text. */
export function TextLink(props: ParentProps<{ to: links.LinkTo }>) {
  return (
    <a
      class="text-link"
      href={props.to.href}
      {...targetOf(props.to)}
      draggable="false"
      onClick={(e) => {
        if (getSelection()?.isCollapsed === false) e.preventDefault();
      }}
    >
      {props.children}
    </a>
  );
}

/** The rest of a commit's message, after its subject. */
export function CommitBody(props: { body: string }) {
  return (
    <pre class="commit-body">
      <For each={stretches(props.body)}>{(s) => (s.isUrl ? <TextLink to={{ kind: "url", href: s.text }}>{s.text}</TextLink> : s.text)}</For>
    </pre>
  );
}

/** Why something couldn't be read, once it has failed. */
export function LoadError(props: { error: unknown }) {
  return (
    <Show when={props.error}>
      <p class="error">
        <Message text={String(props.error)} />
      </p>
    </Show>
  );
}

/** Why what a button did failed, beside the button. */
export function ActionError(props: { error: string | undefined }) {
  return (
    <Show when={props.error}>
      {(error) => (
        <div class="composer-error">
          <Message text={error()} />
        </div>
      )}
    </Show>
  );
}

/** One of the options of a radio group [name]: what it is, then in a few words what it does. */
export function RadioOption(props: ParentProps<{ name: string; checked: boolean; choose: () => void; help: string }>) {
  return (
    <label class="verdict-option">
      <input type="radio" name={props.name} checked={props.checked} onChange={() => props.choose()} />
      <span>
        {props.children}
        <span class="muted">{props.help}</span>
      </span>
    </label>
  );
}

/** How long ago a time was, with the time in full as its tooltip. */
export function Ago(props: { time: A.Time; class?: string }) {
  return (
    <span class={props.class} title={fullTime(props.time)}>
      {ago(props.time)}
    </span>
  );
}

/** Links below a page of a list: to the first page unless it's shown, and to the next if there is one. */
export function PageLinks(props: { first?: string; next?: string }) {
  return (
    <Show when={props.first !== undefined || props.next !== undefined}>
      <nav class="page-links" aria-label="Pages">
        <Show when={props.first}>{(href) => <Link href={href()}>First page</Link>}</Show>
        <Show when={props.next}>{(href) => <Link href={href()}>Next page</Link>}</Show>
      </nav>
    </Show>
  );
}

/** A commit's short id, linking to its page. */
export function CommitLink(props: { oid: A.Oid; title?: string }) {
  return (
    <Link href={links.commit(props.oid)} class="oid-link" title={props.title}>
      <code class="oid">{shortOid(props.oid)}</code>
    </Link>
  );
}

/** Copies a text, and says so for a moment. */
export function CopyButton(props: { text: string; title: string }) {
  const [copied, setCopied] = createSignal(false);
  const copy = async () => {
    await navigator.clipboard.writeText(props.text);
    setCopied(true);
    setTimeout(() => setCopied(false), 1200);
  };
  const title = () => (copied() ? "Copied" : props.title);
  return (
    <button
      type="button"
      class={copied() ? "icon-button copy-button copy-done" : "icon-button copy-button"}
      onClick={copy}
      title={title()}
      aria-label={title()}
    >
      <Show when={copied()} fallback={<CopyIcon />}>
        <CheckIcon />
      </Show>
    </button>
  );
}

/** A button with three dots that opens a menu of links. */
export function MoreMenu(props: ParentProps<{ title: string }>) {
  const id = createUniqueId();
  return (
    <>
      <button type="button" class="icon-button more-button" popovertarget={id} title={props.title} aria-label={props.title}>
        <MoreIcon />
      </button>
      <div id={id} popover="auto" class="more-menu">
        {props.children}
      </div>
    </>
  );
}

/** A branch's name, linking to its page. */
export function BranchLink(props: { name: string }) {
  return (
    <Link href={links.branch(props.name)} class="branch-link">
      <code class="branch">{props.name}</code>
    </Link>
  );
}

/** The branch a review would merge into. A pull request's is on its forge, and has no page here. */
export function BaseBranch(props: { review: A.ReviewSummary }) {
  return (
    <Show when={props.review.pull_request} fallback={<BranchLink name={props.review.base} />}>
      <code class="branch">{props.review.base}</code>
    </Show>
  );
}

/** A pull request's page on its forge, and whether it was merged or closed
    there, which its review doesn't say if it was opened after that. */
export function PullRequestLink(props: { pullRequest: A.PullRequest }) {
  const ended = () => {
    switch (props.pullRequest.state.kind) {
      case "Open":
        return undefined;
      case "Merged":
      case "Closed":
        return props.pullRequest.state.kind;
    }
  };
  return (
    <>
      <a href={props.pullRequest.url} target="_blank" rel="noreferrer">
        Pull request #{props.pullRequest.number_}
      </a>
      <Show when={ended()}>{(kind) => <> <span class={`pill pill-${kind().toLowerCase()}`}>{kind()}</span></>}</Show>
    </>
  );
}

/** A commit's short id, linking to its page, with a button that copies the full id. */
export function CopyableCommit(props: { oid: A.Oid; title?: string }) {
  return (
    <span class="copyable">
      <CommitLink oid={props.oid} title={props.title} />
      <CopyButton text={props.oid} title="Copy the full id" />
    </span>
  );
}

/** A branch's name, linking to its page, with a button that copies it. */
export function CopyableBranch(props: { name: string }) {
  return (
    <span class="copyable">
      <BranchLink name={props.name} />
      <CopyButton text={props.name} title="Copy the branch name" />
    </span>
  );
}

function hue(name: string): number {
  let h = 0;
  for (const ch of name) h = (h * 31 + ch.codePointAt(0)!) % 360;
  return h;
}

const avatarStyle = (name: string, size: number) => ({
  width: `${size}px`,
  height: `${size}px`,
  "font-size": `${Math.round(size * 0.45)}px`,
  "--avatar-hue": String(hue(name)),
});

/** A name drawn as its initial on a colour of its own: a person, or a commit's git author. */
export function Avatar(props: { name: string; size?: number }) {
  return (
    <span class="avatar" title={props.name} style={avatarStyle(props.name, props.size ?? 32)}>
      {props.name.slice(0, 1).toUpperCase()}
    </span>
  );
}

/** An agent, drawn as a robot on a rounded square, as GitHub draws apps. */
function AgentAvatar(props: { name: string; size?: number }) {
  const size = () => props.size ?? 32;
  return (
    <span class="avatar avatar-agent" title={`${props.name} (agent)`} style={avatarStyle(props.name, size())}>
      <RobotIcon size={Math.round(size() * 0.6)} />
    </span>
  );
}

/** A git-nit author's avatar, by their kind. */
export function AuthorAvatar(props: { author: A.Author; size?: number }) {
  switch (props.author.kind.kind) {
    case "Person":
      return <Avatar name={props.author.name} size={props.size} />;
    case "Agent":
      return <AgentAvatar name={props.author.name} size={props.size} />;
  }
}

/** A git-nit author's name, with an "agent" label for an agent, as GitHub labels bots. */
export function AuthorName(props: { author: A.Author }) {
  const label = () => {
    switch (props.author.kind.kind) {
      case "Person":
        return undefined;
      case "Agent":
        return <span class="agent-label">agent</span>;
    }
  };
  return (
    <>
      {props.author.name}
      {label()}
    </>
  );
}

export function ReviewStateIcon(props: { state: A.ReviewStateKind; class?: string }): JSX.Element {
  switch (props.state.kind) {
    case "Open":
      return <OpenIcon class={props.class} />;
    case "Approved":
      return <ApprovedIcon class={props.class} />;
    case "Closed":
      return <ClosedIcon class={props.class} />;
  }
}

/** The review's state as a filled badge, as at the top of its page. */
export function ReviewStateBadge(props: { state: A.ReviewState }) {
  return (
    <span class={`badge badge-${props.state.kind.toLowerCase()}`}>
      <ReviewStateIcon state={props.state} />
      {reviewState(props.state)}
    </span>
  );
}

/** Collapses or expands what it heads: a file of the diff or a thread. */
export function CollapseButton(props: { collapsed: boolean; toggle: () => void }) {
  return (
    <button
      class={props.collapsed ? "collapse collapse-closed" : "collapse"}
      onClick={() => props.toggle()}
      title={props.collapsed ? "Expand" : "Collapse"}
    >
      <ChevronIcon />
    </button>
  );
}

export function ThreadStatePill(props: { state: A.ThreadState }) {
  return <span class={`pill pill-${props.state.kind.toLowerCase()}`}>{threadState(props.state)}</span>;
}

/** Five squares sharing out a file's additions and deletions, as GitHub draws them. */
export function DiffStat(props: { additions: number; deletions: number }) {
  const squares = () => {
    const total = props.additions + props.deletions;
    if (total === 0) return Array<"none">(5).fill("none");
    const adds = Math.round((props.additions / total) * 5);
    const dels = Math.min(5 - adds, Math.round((props.deletions / total) * 5));
    return [
      ...Array<"add">(adds).fill("add"),
      ...Array<"del">(dels).fill("del"),
      ...Array<"none">(5 - adds - dels).fill("none"),
    ];
  };
  return (
    <span class="diffstat" title={`${props.additions} additions, ${props.deletions} deletions`}>
      <span class="added-count">+{props.additions}</span>
      <span class="deleted-count">−{props.deletions}</span>
      <span class="squares">
        {squares().map((s) => (
          <span class={`square square-${s}`} />
        ))}
      </span>
    </span>
  );
}
