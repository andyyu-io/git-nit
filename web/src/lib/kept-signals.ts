import { createSignal, type Signal } from "solid-js";

/** Values by key, each made when it is first asked for and kept while the page
    is open, so they survive what draws them being scrolled away. */
export function kept<T>(make: () => T): (key: string) => T {
  const made = new Map<string, T>();
  return (key) => {
    const known = made.get(key);
    if (known !== undefined) return known;
    const value = make();
    made.set(key, value);
    return value;
  };
}

/** Signals by key, each starting with [initial]. */
export const keptSignals = <T>(initial: T): ((key: string) => Signal<T>) => kept(() => createSignal(initial));
