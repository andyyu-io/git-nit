import { createSignal, type Signal } from "solid-js";

/** Signals by key, each made with [initial] when it is first asked for and kept
    while the page is open, so what they hold survives what draws it being
    scrolled away. */
export function keptSignals<T>(initial: T): (key: string) => Signal<T> {
  const kept = new Map<string, Signal<T>>();
  return (key) => {
    const known = kept.get(key);
    if (known) return known;
    const made = createSignal(initial);
    kept.set(key, made);
    return made;
  };
}
