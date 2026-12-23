import { createSignal } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { namesByLine, type FileNames, type Spot } from "./names";

/* The names of the files drawn, read ahead so that what is under the pointer
   is known at once. */

const [read, setRead] = createSignal<ReadonlyMap<string, FileNames>>(new Map());
const asked = new Set<string>();

const key = (commit: A.Oid, path: string) => `${commit}:${path}`;

/** Reads a file's names once, at a commit that has an index. */
export async function readNames(commit: A.Oid, path: string): Promise<void> {
  const k = key(commit, path);
  if (asked.has(k)) return;
  asked.add(k);
  try {
    const names = namesByLine(commit, await client.names(commit, path));
    setRead((files) => new Map(files).set(k, names));
  } catch (e) {
    console.warn("couldn't read the names of", path, e);
    asked.delete(k);
  }
}

/** The names of the file a line is in, once they are read. */
export const fileNames = ({ commit, path }: Spot): FileNames | undefined => read().get(key(commit, path));
