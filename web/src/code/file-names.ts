import { createSignal } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { memo } from "../lib/memo";
import { namesByLine, type FileNames, type Spot } from "./names";

/* The names of the files drawn, read ahead so that what is under the pointer
   is known at once. */

const [read, setRead] = createSignal<ReadonlyMap<string, FileNames>>(new Map());

const key = (commit: A.Oid, path: string) => `${commit}:${path}`;

const load = memo(key, async (commit, path) => {
  const names = namesByLine(commit, await client.names(commit, path));
  setRead((files) => new Map(files).set(key(commit, path), names));
});

/** Reads a file's names once, at a commit that has an index. */
export async function readNames(commit: A.Oid, path: string): Promise<void> {
  try {
    await load(commit, path);
  } catch (e) {
    console.warn("couldn't read the names of", path, e);
  }
}

/** The names of the file a line is in, once they are read. */
export const fileNames = ({ commit, path }: Spot): FileNames | undefined => read().get(key(commit, path));
