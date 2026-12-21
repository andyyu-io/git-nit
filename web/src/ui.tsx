import type { JSX } from "solid-js";
import type * as A from "./api";
import { ApprovedIcon, ClosedIcon, OpenIcon } from "./icons";
import { reviewState, threadState } from "./format";

function hue(name: string): number {
  let h = 0;
  for (const ch of name) h = (h * 31 + ch.codePointAt(0)!) % 360;
  return h;
}

/** A person or agent, drawn as their initial on a colour of their own. */
export function Avatar(props: { name: A.Author; size?: number }) {
  const size = () => props.size ?? 32;
  return (
    <span
      class="avatar"
      title={props.name}
      style={{
        width: `${size()}px`,
        height: `${size()}px`,
        "font-size": `${Math.round(size() * 0.45)}px`,
        "--avatar-hue": String(hue(props.name)),
      }}
    >
      {props.name.slice(0, 1).toUpperCase()}
    </span>
  );
}

export function ReviewStateIcon(props: { state: A.ReviewState; class?: string }): JSX.Element {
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
