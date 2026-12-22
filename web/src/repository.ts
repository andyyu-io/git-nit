import { createSignal } from "solid-js";
import * as client from "./client";
import * as format from "./format";

type Named = ReturnType<typeof format.repository>;

const [current, setCurrent] = createSignal<Named>();

/** The repository the server serves, which doesn't change while it runs. */
export function repository(): Named {
  const r = current();
  if (!r) throw new Error("repository() before load()");
  return r;
}

/** Asks the server which repository it serves, and names the tab after it. Call once, before the first render. */
export async function load(): Promise<void> {
  const r = format.repository(await client.repository());
  setCurrent(r);
  document.title = `${r.name} · git-nit`;
}
