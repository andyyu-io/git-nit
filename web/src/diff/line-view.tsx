import { Show } from "solid-js";
import type * as A from "../api";
import { oldSide, newSide, isPicked, type Target } from "./diff-rows";
import { lineNo, type Line } from "../code/diffs";
import type { SplitItem } from "../code/items";
import type { Highlights } from "../highlight/highlight";
import { PlusIcon } from "../ui/icons";
import { anchor, type LineRef } from "../lib/links";
import { pointing } from "../code/pointing";
import { Text } from "../code/text";
import { useDiff } from "./diff-context";

/** How a line stands out: as the one the URL names, and for a moment once gone to. */
type Standing = "plain" | "target" | "flashed";

export function standing(isAt: (t: Target | undefined) => boolean, target: Target | undefined, flashed: Target | undefined) {
  if (isAt(flashed)) return "flashed";
  return isAt(target) ? "target" : "plain";
}

function standingClass(s: Standing): string | undefined {
  switch (s) {
    case "plain":
      return undefined;
    case "target":
      return "line-target";
    case "flashed":
      return "line-target line-flash";
  }
}

/** The button on a line that starts a thread on it; drag from it to pick more lines. */
function AddComment(props: { file: number; side: A.Side; line: number }) {
  const { commenting } = useDiff();
  return (
    <Show when={commenting()}>
      {(c) => (
        <button
          class="add-comment"
          title="Comment on this line; drag to pick more"
          onMouseDown={(e) => {
            if (e.button !== 0) return;
            e.preventDefault();
            c().begin(props.file, props.side, props.line);
          }}
        >
          <PlusIcon />
        </button>
      )}
    </Show>
  );
}

/** The highlights of a file's two sides, where its language has a grammar. */
export type FileColours = { old?: Highlights; new_?: Highlights };

/** The text of a line on one side of a file, whose names can be clicked. */
function Code(props: { line: Line; file: number; side: A.Side; colours?: FileColours }) {
  const { spotOf, nameOf, peek } = useDiff();
  const highlights = () => {
    switch (props.side.kind) {
      case "Old":
        return props.colours?.old;
      case "New":
        return props.colours?.new_;
    }
  };
  const no = () => lineNo(props.line, props.side)!;
  const name = () => nameOf(props.file, props.side, no());
  return (
    <Text
      text={props.line.text}
      urls="linked"
      segments={props.line.type === "normal" ? undefined : props.line.segments}
      highlights={highlights()}
      line={no()}
      open={peek.nameIn(name())}
      pointing={pointing(
        () => spotOf(props.file, props.side, no()),
        (e, at) => peek.click(e, at, name()),
      )}
    />
  );
}

/** A line's number on one side, linking to the line; blank on a side it isn't on. */
function LineNo(props: { path: string; line: Line; side: LineRef["side"] }) {
  const no = lineNo(props.line, props.side);
  if (no === undefined) return <span class="no" />;
  return (
    <a class="no" href={anchor({ path: props.path, line: { side: props.side, line: no } })} bool:noscroll={true}>
      {no}
    </a>
  );
}

/** What says that a line was added or deleted: its class, and the sign before its text. */
function change(l: Line): { class: string | undefined; sign: string | undefined } {
  switch (l.type) {
    case "normal":
      return { class: undefined, sign: undefined };
    case "add":
      return { class: "added", sign: "+" };
    case "del":
      return { class: "deleted", sign: "−" };
  }
}

type LineProps = { line: Line; file: number; path: string; colours?: FileColours; standing: Standing };

/** The class and the pointer's handler of a line, or of the half of one on [side]. */
function useLine(props: LineProps, base: "line" | "half", side?: A.Side) {
  const { commenting } = useDiff();
  const picked = () => isPicked(commenting()?.picked(), props.file, props.line, side);
  return {
    class: () =>
      [base, change(props.line).class, standingClass(props.standing), picked() && "line-picked"]
        .filter(Boolean)
        .join(" "),
    over: () => commenting()?.over(props.file, props.line, side),
  };
}

/** A line's sign, with its comment button, and its text, as they are on one side. */
function LineText(props: LineProps & { side: A.Side }) {
  return (
    <>
      <span class="marker">
        {change(props.line).sign}
        <AddComment file={props.file} side={props.side} line={lineNo(props.line, props.side)!} />
      </span>
      <Code line={props.line} file={props.file} side={props.side} colours={props.colours} />
    </>
  );
}

/** The side a unified line's text is of, and its comment button starts a
    thread on: the new side, unless the line is only on the old. */
function unifiedSide(l: Line): A.Side {
  switch (l.type) {
    case "normal":
    case "add":
      return newSide;
    case "del":
      return oldSide;
  }
}

export function LineView(props: LineProps) {
  const line = useLine(props, "line");
  return (
    <div class={line.class()} onMouseEnter={line.over}>
      <LineNo path={props.path} line={props.line} side={oldSide} />
      <LineNo path={props.path} line={props.line} side={newSide} />
      <LineText {...props} side={unifiedSide(props.line)} />
    </div>
  );
}

type HalfProps = Omit<LineProps, "line"> & { side: LineRef["side"] };

function Half(props: HalfProps & { line?: Line }) {
  return (
    <Show when={props.line} fallback={<span class="half half-empty" />}>
      {(l) => <HalfLine {...props} line={l()} />}
    </Show>
  );
}

function HalfLine(props: HalfProps & { line: Line }) {
  const half = useLine(props, "half", props.side);
  return (
    <span class={half.class()} onMouseEnter={half.over}>
      <LineNo path={props.path} line={props.line} side={props.side} />
      <LineText {...props} />
    </span>
  );
}

export function PairView(props: {
  pair: Extract<SplitItem, { kind: "pair" }>;
  file: number;
  path: string;
  colours?: FileColours;
  standing: { old: Standing; new_: Standing };
}) {
  return (
    <div class="line split-line">
      <Half
        line={props.pair.old}
        side={oldSide}
        file={props.file}
        path={props.path}
        colours={props.colours}
        standing={props.standing.old}
      />
      <Half
        line={props.pair.new_}
        side={newSide}
        file={props.file}
        path={props.path}
        colours={props.colours}
        standing={props.standing.new_}
      />
    </div>
  );
}
