import type { Segment } from "./diffs.ts";
import type { CaptureName, Highlights, Run } from "../highlight/highlight.ts";

/** The classes a capture is drawn with: function.builtin is drawn as
    hl-function and hl-function-builtin (highlight.css). */
export function captureClass(name: CaptureName): string {
  const parts = name.split(".");
  return parts.map((_, i) => `hl-${parts.slice(0, i + 1).join("-")}`).join(" ");
}

/** A piece of a line, drawn with a capture's classes, and marked when its words changed. */
export type Piece = { text: string; class?: string; changed: boolean };

/** Cuts a line where either its syntax runs or its changed words begin or end. */
export function pieces(text: string, runs: Run[] | undefined, names: CaptureName[], segments: Segment[] | undefined): Piece[] {
  const cuts = new Set<number>([0, text.length]);
  for (const [s, e] of runs ?? []) cuts.add(Math.min(s, text.length)).add(Math.min(e, text.length));
  const changed: [number, number][] = [];
  let at = 0;
  for (const s of segments ?? []) {
    if (s.changed) changed.push([at, at + s.text.length]);
    at += s.text.length;
    cuts.add(at);
  }
  const points = [...cuts].sort((a, b) => a - b);
  const out: Piece[] = [];
  for (let i = 0; i + 1 < points.length; i++) {
    const s = points[i]!;
    const e = points[i + 1]!;
    if (s === e) continue;
    const run = runs?.find(([rs, re]) => rs <= s && e <= re);
    out.push({
      text: text.slice(s, e),
      class: run && captureClass(names[run[2]]!),
      changed: changed.some(([cs, ce]) => cs <= s && e <= ce),
    });
  }
  return out;
}
