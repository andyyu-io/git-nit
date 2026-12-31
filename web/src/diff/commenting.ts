import { createMemo, createSignal } from "solid-js";
import type * as A from "../api";
import { createKeptFocus } from "../lib/kept-focus";
import { listen } from "../lib/listen";
import type { Commenting } from "./diff-context";
import type { Span } from "./diff-rows";
import { lineNo, pathOn, type ParsedFile } from "../code/diffs";
import { written, type Drafting } from "../threads/draft";

/** Lines being picked by dragging from a line's comment button: where the
    drag started and the line it is over now. */
type Picking = { file: number; side: A.Side; from: number; to: number };

const spanOf = (p: Picking): Span => ({
  file: p.file,
  side: p.side,
  first: Math.min(p.from, p.to),
  last: Math.max(p.from, p.to),
});

/** Starting a thread on lines of a diff: picking them, then writing the comment. */
export function createCommenting(files: () => ParsedFile[], canDraft: () => Drafting | undefined) {
  const [picking, setPicking] = createSignal<Picking>();
  const [composing, setComposing] = createSignal<Span>();
  const [composerText, setComposerText] = createSignal("");
  const focus = createKeptFocus();
  const finishPicking = () => {
    const p = picking();
    if (!p) return;
    setPicking(undefined);
    focus.open();
    setComposing(spanOf(p));
  };
  listen(window, "mouseup", finishPicking);
  const commenting = createMemo((): Commenting | undefined => {
    const drafting = canDraft();
    return (
      drafting && {
        begin: (file, side, line) => setPicking({ file, side, from: line, to: line }),
        over: (file, l, side) => {
          const p = picking();
          if (!p || p.file !== file || (side && side.kind !== p.side.kind)) return;
          const n = lineNo(l, p.side);
          if (n !== undefined && n !== p.to) setPicking({ ...p, to: n });
        },
        picked: () => {
          const p = picking();
          return p ? spanOf(p) : composing();
        },
        text: composerText,
        setText: setComposerText,
        cancel: () => {
          setComposing(undefined);
          setComposerText("");
        },
        submit: async (span, write) => {
          const path = pathOn(files()[span.file]!.file, span.side);
          if (path === undefined) throw new Error("the file has no lines on that side");
          await write(
            {
              kind: "Start_thread",
              value: { path, side: span.side, line_start: span.first, line_end: span.last, body: composerText() },
            },
            () => setComposerText(""),
          );
          if (composing() === span && written(composerText()) === undefined) setComposing(undefined);
        },
        drafting,
        focus,
      }
    );
  });
  const canStart = createMemo(() => canDraft() !== undefined);
  /** The comment box's row, the same one until the box moves. */
  const box = createMemo(() => {
    const c = canStart() ? composing() : undefined;
    return c && { kind: "composer" as const, span: c, file: c.file };
  });
  /** Moves the comment box to where its lines are in a new diff. If none of
      their file is left the box closes, and its text is in the next one opened. */
  const move = (to: (span: Span) => Span | undefined) => {
    setPicking(undefined);
    const c = composing();
    if (c) setComposing(to(c));
    return composing();
  };
  return { commenting, box, move };
}
