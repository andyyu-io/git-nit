import { createEffect, createSignal, on, onCleanup } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { listen } from "../lib/listen";
import { hasIndex, settled } from "./index-state";
import { connected, lastEvent } from "../lib/live";

const pollMs = 2000;

/** What was last heard about a commit's index, and what has it tried again if
    it failed. */
export type Heard = { commit: A.Oid; state: A.IndexState; retry: () => Promise<void> };

/** Follows whether a commit has an index, for as long as that may change.
    Viewing it asks for it to be indexed next, while the page is in sight. */
export function followIndex(commit: () => A.Oid, how: "view" | "follow"): () => Heard | undefined {
  const read = how === "view" ? client.viewIndex : client.indexState;
  const [heard, setHeard] = createSignal<Heard>();
  let timer: number | undefined;
  /** Counts the questions, so an answer that comes after a later one is dropped. */
  let turn = 0;
  const ask = async () => {
    const mine = ++turn;
    window.clearTimeout(timer);
    const asked = commit();
    const state = await read(asked).catch((e: unknown) => {
      console.warn("couldn't ask about the index of", asked, e);
      return undefined;
    });
    if (mine !== turn) return;
    if (state) setHeard({ commit: asked, state, retry: () => retry(asked) });
    if (!state || settled(state) === "not yet") timer = window.setTimeout(askIfSeen, pollMs);
  };
  const retry = async (failed: A.Oid) => {
    await client.retryIndex(failed);
    await ask();
  };
  /** A page out of sight asks once it is seen again. */
  const askIfSeen = () => {
    if (!document.hidden) void ask();
  };
  const isForGood = () => {
    const h = heard();
    return h !== undefined && h.commit === commit() && settled(h.state) === "for good";
  };
  const askAgain = () => {
    if (!isForGood()) askIfSeen();
  };
  createEffect(on(commit, () => void ask()));
  createEffect(on([connected, lastEvent], askAgain, { defer: true }));
  listen(window, "focus", askAgain);
  listen(document, "visibilitychange", askAgain);
  onCleanup(() => {
    turn++;
    window.clearTimeout(timer);
  });
  return heard;
}

/** Whether a commit is known to have an index. */
export const isIndexed = (heard: Heard | undefined, commit: A.Oid) =>
  heard !== undefined && heard.commit === commit && hasIndex(heard.state);
