import { createSignal } from "solid-js";
import type * as A from "../api";
import * as client from "./client";

const [current, setCurrent] = createSignal<A.Author>();

/** Who the page acts as: the author the server runs as, which doesn't change while it runs. */
export function me(): A.Author {
  const m = current();
  if (!m) throw new Error("me() before load()");
  return m;
}

/** Asks the server who it acts as. Call once, before the first render. */
export async function load(): Promise<void> {
  setCurrent(await client.me());
}
