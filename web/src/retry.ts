import { ApiError, NoAnswer } from "./failure.ts";

/** Whether a failure may pass if the request is sent again: no answer or a server error may, a client error won't. */
function transient(e: unknown): boolean {
  if (e instanceof NoAnswer) return true;
  if (!(e instanceof ApiError)) return false;
  switch (e.fault) {
    case "server":
      return true;
    case "client":
      return false;
  }
}

/** Calls `attempt` until it succeeds, waiting each of `delays` in turn after a
    transient failure, so it's tried at most once more than there are delays.
    Fails at once on any other failure, and otherwise as the last try did. */
export async function retry<T>(attempt: () => Promise<T>, delays: readonly number[]): Promise<T> {
  for (const ms of delays) {
    try {
      return await attempt();
    } catch (e) {
      if (!transient(e)) throw e;
      await new Promise((resolve) => setTimeout(resolve, ms));
    }
  }
  return attempt();
}
