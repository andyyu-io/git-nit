import { createSignal } from "solid-js";
import type * as A from "../api";
import { blobText } from "../lib/blobs";
import * as client from "../lib/client";
import { splitLines } from "./diffs";
import { highlights, type Highlights } from "../highlight/highlight";

/** A file's lines, coloured once that is worked out, or why it can't be read. */
export type Source =
  | { kind: "read"; lines: readonly string[]; colours?: Highlights }
  | { kind: "failed"; error: unknown };

/** The files of a commit that a list shows lines of, each read once. */
export class Sources {
  private readonly signal = createSignal<ReadonlyMap<string, Source>>(new Map());
  private readonly reading = new Map<string, Promise<void>>();
  constructor(private readonly commit: A.Oid) {}

  /** The file as read so far. */
  get(path: string): Source | undefined {
    return this.signal[0]().get(path);
  }

  /** Reads a file; done once it is coloured, or can't be read. */
  read(path: string): Promise<void> {
    const reading = this.reading.get(path) ?? this.load(path);
    this.reading.set(path, reading);
    return reading;
  }

  private set(path: string, source: Source) {
    this.signal[1]((sources) => new Map(sources).set(path, source));
  }

  private async load(path: string): Promise<void> {
    try {
      const version = await client.file(this.commit, path);
      const lines = splitLines(await blobText(version.blob));
      this.set(path, { kind: "read", lines });
      const colours = await highlights(version);
      if (colours) this.set(path, { kind: "read", lines, colours });
    } catch (error) {
      this.set(path, { kind: "failed", error });
    }
  }
}
