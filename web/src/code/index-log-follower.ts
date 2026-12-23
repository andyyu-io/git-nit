import { createEffect, createSignal, on, onCleanup } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { ApiError } from "../lib/failure";
import { added, type Log } from "./index-log";

const pollMs = 1000;

/** What was read of a commit's index log, or why there is none. */
export type Read = { kind: "log"; log: Log } | { kind: "error"; error: ApiError };

/** Follows what the index command prints for a commit, until it has ended and
    `mayRun` says it won't run on the commit again. */
export function followIndexLog(commit: () => A.Oid, mayRun: () => boolean): () => Read | undefined {
  const [read, setRead] = createSignal<Read>();
  let timer: number | undefined;
  /** Counts the times it started following, so an answer to an earlier one is dropped. */
  let turn = 0;
  const follow = async (oid: A.Oid, mine: number, log: Log | undefined): Promise<void> => {
    const again = (next: Log | undefined) => {
      timer = window.setTimeout(() => void follow(oid, mine, next), pollMs);
    };
    try {
      const answer = await client.indexLog(oid, log?.next ?? 0);
      if (mine !== turn) return;
      const next = added(log, answer);
      if (next === undefined) return follow(oid, mine, undefined);
      setRead({ kind: "log", log: next });
      if (!next.ended || mayRun()) again(next);
    } catch (e) {
      if (mine !== turn) return;
      if (!(e instanceof ApiError)) {
        console.warn("couldn't read the index log of", oid, e);
        return again(log);
      }
      setRead({ kind: "error", error: e });
      if (mayRun()) again(undefined);
    }
  };
  const start = () => {
    window.clearTimeout(timer);
    void follow(commit(), ++turn, undefined);
  };
  createEffect(
    on(commit, () => {
      setRead(undefined);
      start();
    }),
  );
  createEffect(on(mayRun, (may) => may && start(), { defer: true }));
  onCleanup(() => {
    turn++;
    window.clearTimeout(timer);
  });
  return read;
}
