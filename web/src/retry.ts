/** Calls `attempt` until it succeeds, waiting each of `delays` in turn after a
    failure, so it's tried once more than there are delays. Fails as the last
    try did. */
export async function retry<T>(attempt: () => Promise<T>, delays: readonly number[]): Promise<T> {
  for (const ms of delays) {
    try {
      return await attempt();
    } catch {
      await new Promise((resolve) => setTimeout(resolve, ms));
    }
  }
  return attempt();
}
