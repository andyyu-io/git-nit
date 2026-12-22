import type * as A from "./api";
import * as client from "./client";
import { nameAt, namesByLine, type FileNames, type Name, type Spot } from "./names";

/* The names of the files drawn, read ahead so that what is under the pointer
   is known at once. */

const read = new Map<string, FileNames>();
const asked = new Set<string>();

const key = (commit: A.Oid, path: string) => `${commit}:${path}`;

/** Reads a file's names once, at a commit that has an index. */
export async function readNames(commit: A.Oid, path: string): Promise<void> {
  const k = key(commit, path);
  if (asked.has(k)) return;
  asked.add(k);
  try {
    read.set(k, namesByLine(await client.names(commit, path)));
  } catch (e) {
    console.warn("couldn't read the names of", path, e);
    asked.delete(k);
  }
}

/** The name at a character of a line, if it can be looked up. */
export const nameOf = (spot: Spot, character: number): Name | undefined =>
  nameAt(read.get(key(spot.commit, spot.path))?.get(spot.line) ?? [], character);
