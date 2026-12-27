import { createEffect, createSignal, on, onCleanup } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { message } from "../lib/failure";

/** How far reading a log has got. */
export type Progress = { kind: "reading" } | { kind: "ended" } | { kind: "failed"; message: string };

/** Where the text of a log goes. */
export type Sink = { clear: () => void; add: (text: string) => void };

/** Reads what the index command prints for a commit into `sink` as it comes,
    and again when it starts another run, at `runStartedAt`, or has run since it
    was `waiting` to: a short run can be over before the page hears of it. */
export function followIndexLog(
  commit: () => A.Oid,
  runStartedAt: () => A.Time | undefined,
  waiting: () => boolean | undefined,
  sink: Sink,
): () => Progress {
  const [progress, setProgress] = createSignal<Progress>({ kind: "reading" });
  let current = new AbortController();
  const read = async () => {
    current.abort();
    const mine = (current = new AbortController());
    setProgress({ kind: "reading" });
    sink.clear();
    try {
      for await (const text of client.indexLog(commit(), mine.signal)) {
        if (mine.signal.aborted) return;
        sink.add(text);
      }
      if (!mine.signal.aborted) setProgress({ kind: "ended" });
    } catch (e) {
      if (mine.signal.aborted) return;
      setProgress({ kind: "failed", message: message(e) });
    }
  };
  createEffect(on(commit, () => void read()));
  /** A run's log ends by itself, so one still being read is the latest. */
  const readAgain = () => progress().kind !== "reading" && void read();
  createEffect(on(runStartedAt, (at) => at !== undefined && readAgain(), { defer: true }));
  createEffect(on(waiting, (now, before) => before === true && now === false && readAgain(), { defer: true }));
  onCleanup(() => current.abort());
  return progress;
}
