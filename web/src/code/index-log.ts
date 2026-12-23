import type * as A from "../api.ts";

/** What has been read of a run's output. */
export type Log = { startedAt: A.Time; text: string; next: number; ended: boolean };

/** What is read once an answer is added to it; undefined if the answer is part
    of another run's output, which is then to be read from its start. */
export function added(log: Log | undefined, answer: A.IndexLog): Log | undefined {
  if (log !== undefined && log.startedAt !== answer.started_at) return undefined;
  return {
    startedAt: answer.started_at,
    text: (log?.text ?? "") + answer.text,
    next: answer.next,
    ended: answer.ended,
  };
}
