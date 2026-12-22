import type { JSX } from "solid-js";
import type * as A from "./api";
import type { Look } from "./index-state";

function Svg(props: { class?: string; size?: number; children: JSX.Element }) {
  return (
    <svg
      class={`icon ${props.class ?? ""}`}
      width={props.size ?? 16}
      height={props.size ?? 16}
      viewBox="0 0 16 16"
      fill="none"
      stroke="currentColor"
      stroke-width="1.5"
      stroke-linecap="round"
      stroke-linejoin="round"
      aria-hidden="true"
    >
      {props.children}
    </svg>
  );
}

export const ExpandUpIcon = () => (
  <Svg>
    <path d="M8 11V4.5M5 7.25 8 4.25l3 3M3.5 13.25h9" />
  </Svg>
);

export const ExpandDownIcon = () => (
  <Svg>
    <path d="M8 5v6.5M5 8.75l3 3 3-3M3.5 2.75h9" />
  </Svg>
);

export const ExpandAllIcon = () => (
  <Svg>
    <path d="M8 1.75v4.5M5.5 3.75 8 1.25l2.5 2.5M8 14.25v-4.5M5.5 12.25 8 14.75l2.5-2.5M3.5 8h9" />
  </Svg>
);

export const OpenIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <circle cx="8" cy="8" r="6.25" />
    <circle cx="8" cy="8" r="1.75" fill="currentColor" />
  </Svg>
);

export const ApprovedIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <circle cx="8" cy="8" r="6.25" />
    <path d="M5.25 8.25 7.1 10.1 10.9 6" />
  </Svg>
);

export const ClosedIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <circle cx="8" cy="8" r="6.25" />
    <path d="M5.75 5.75 10.25 10.25M10.25 5.75 5.75 10.25" />
  </Svg>
);

export const RobotIcon = (p: { class?: string; size?: number }) => (
  <Svg class={p.class} size={p.size}>
    <rect x="3" y="5" width="10" height="8" rx="2" />
    <path d="M8 5V3M1.5 8.5v2M14.5 8.5v2" />
    <circle cx="8" cy="2.25" r="0.75" fill="currentColor" />
    <circle cx="6" cy="9" r="1" fill="currentColor" stroke="none" />
    <circle cx="10" cy="9" r="1" fill="currentColor" stroke="none" />
  </Svg>
);

export const CommitIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <circle cx="8" cy="8" r="2.5" />
    <path d="M1 8h4.5M10.5 8H15" />
  </Svg>
);

export const CommentIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <path d="M2.5 3.5a1 1 0 0 1 1-1h9a1 1 0 0 1 1 1v6.5a1 1 0 0 1-1 1H7l-3 2.5V11H3.5a1 1 0 0 1-1-1z" />
  </Svg>
);

export const FileIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <path d="M4 1.75h5L12.25 5v9.25H4z" />
    <path d="M9 1.75V5h3.25" />
  </Svg>
);

function statusMark(status: A.FileStatus): JSX.Element {
  switch (status.kind) {
    case "Added":
      return <path d="M8 7.5v4M6 9.5h4" />;
    case "Deleted":
      return <path d="M6 9.5h4" />;
    case "Renamed":
    case "Copied":
      return <path d="M5.75 9.5h4.5M8.75 8l1.5 1.5-1.5 1.5" />;
    case "Modified":
    case "Type_changed":
      return <circle cx="8" cy="9.5" r="1.25" fill="currentColor" />;
  }
}

/** A file, marked with how it changed. */
export const FileStatusIcon = (p: { status: A.FileStatus }) => (
  <Svg class={`file-status-icon status-${p.status.kind.toLowerCase()}`}>
    <path d="M3.25 1.75h6l3.5 3.5v9h-9.5z" />
    {statusMark(p.status)}
  </Svg>
);

export const PlusIcon = () => (
  <Svg>
    <path d="M8 3v10M3 8h10" />
  </Svg>
);

export const FolderIcon =(p: { class?: string }) => (
  <Svg class={p.class}>
    <path d="M1.75 3.25h4.5l1.5 1.5h6.5v8H1.75z" />
  </Svg>
);

export const BranchIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <circle cx="4.5" cy="3.5" r="1.5" />
    <circle cx="4.5" cy="12.5" r="1.5" />
    <circle cx="11.5" cy="5" r="1.5" />
    <path d="M4.5 5v6M11.5 6.5c0 3-7 2-7 4.5" />
  </Svg>
);

export const ChevronIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <path d="m4.5 6 3.5 3.5L11.5 6" />
  </Svg>
);

export const CopyIcon = (p: { class?: string }) => (
  <Svg class={p.class}>
    <rect x="5.25" y="5.25" width="8" height="8.5" rx="1.25" />
    <path d="M10.75 5.25v-2a1 1 0 0 0-1-1h-6a1 1 0 0 0-1 1v7.5a1 1 0 0 0 1 1h2" />
  </Svg>
);

export const BackIcon = () => (
  <Svg>
    <path d="M13 8H3.5M7 4.25 3.25 8 7 11.75" />
  </Svg>
);

export const CloseIcon = () => (
  <Svg>
    <path d="m4 4 8 8M12 4l-8 8" />
  </Svg>
);

/** To a line of the same page. */
export const JumpIcon = () => (
  <Svg size={14}>
    <path d="M8 2.75v7M5 7l3 3 3-3M3.5 13.25h9" />
  </Svg>
);

function lookMark(look: Look): JSX.Element {
  switch (look) {
    case "ready":
      return undefined;
    case "busy":
      return <circle class="busy-dot" cx="8" cy="8" r="1.5" fill="currentColor" stroke="none" />;
    case "waiting":
      return <path d="M6.6 8h.01M9.4 8h.01" stroke-width="1.75" />;
    case "warning":
      return <path d="M8 5.25v3M8 10.75h.01" />;
    case "error":
      return <path d="m6.6 6.6 2.8 2.8M9.4 6.6 6.6 9.4" />;
    case "off":
      return <path d="M3 13.5 13 2.5" />;
  }
}

/** Braces, as VS Code marks what it knows of a language, with how a commit's index looks. */
export const BracesIcon = (p: { look: Look }) => (
  <Svg>
    <path d="M5.25 2.25h-.5a1.5 1.5 0 0 0-1.5 1.5v2.5L1.75 8l1.5 1.75v2.5a1.5 1.5 0 0 0 1.5 1.5h.5" />
    <path d="M10.75 2.25h.5a1.5 1.5 0 0 1 1.5 1.5v2.5L14.25 8l-1.5 1.75v2.5a1.5 1.5 0 0 1-1.5 1.5h-.5" />
    {lookMark(p.look)}
  </Svg>
);
