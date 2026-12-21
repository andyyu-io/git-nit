import type * as A from "./api";
import { blobText } from "./blobs";
import { byPath, type GrammarPath } from "./filetype";
import type { Names } from "./names";

declare const brand: unique symbol;

/** An absolute URL. */
export type Url = string & { readonly [brand]: "Url" };

/** Where the grammars are served from (nix/grammars.nix, published by CI). */
const grammarsUrl = (import.meta.env.VITE_GRAMMARS_URL ?? "https://git-nit.andyyu.io/grammars") as Url;

export const grammarUrl = (path: GrammarPath): Url => `${grammarsUrl}/${path}` as Url;

/** A capture's name in a highlights query, such as function.builtin. */
export type CaptureName = string;

/** A run of a line, in UTF-16 units: [start, end) and an index into names. */
export type Run = [start: number, end: number, capture: number];

/** A file's captures as runs on each line (0-based). */
export type Highlights = { names: CaptureName[]; lines: Run[][] };

/** What a file's syntax tree gives: its highlights, and its names resolved
    where its language has a locals or a tags query. */
export type Syntax = { highlights: Highlights; names: Names | undefined };

export type RequestId = number;

/** Read a file's text; the worker finds its language from its path and
    its #! line. */
export type Request = { id: RequestId; path: string; text: string };

export type Response =
  | { id: RequestId; kind: "done"; syntax: Syntax }
  | { id: RequestId; kind: "plain"; reason: "no-grammar" | "too-long" }
  | { id: RequestId; kind: "failed"; error: string };

let worker: Worker | undefined;
let nextId: RequestId = 0;
const pending = new Map<RequestId, (s: Syntax | undefined) => void>();
const cache = new Map<A.BlobId, Promise<Syntax | undefined>>();

function start(): Worker {
  const w = new Worker(new URL("./highlight-worker.ts", import.meta.url), { type: "module" });
  w.onmessage = (e: MessageEvent<Response>) => {
    const r = e.data;
    const resolve = pending.get(r.id);
    pending.delete(r.id);
    switch (r.kind) {
      case "done":
        return resolve?.(r.syntax);
      case "plain":
        return resolve?.(undefined);
      case "failed":
        console.warn("highlighting failed", r.error);
        return resolve?.(undefined);
    }
  };
  return w;
}

/** The syntax of a file version, or undefined when it has no grammar or
    reading it failed. Cached by blob, which never changes. A path that
    can't have a grammar never reaches the worker. */
export function syntax(v: A.FileVersion): Promise<Syntax | undefined> {
  if (byPath(v.path).kind === "none") return Promise.resolve(undefined);
  let h = cache.get(v.blob);
  if (!h) {
    h = blobText(v.blob).then(
      (text) => {
        worker ??= start();
        const w = worker;
        const id = nextId++;
        return new Promise<Syntax | undefined>((resolve) => {
          pending.set(id, resolve);
          const req: Request = { id, path: v.path, text };
          w.postMessage(req);
        });
      },
      (err: unknown) => {
        console.warn("no text to highlight", v.blob, err);
        cache.delete(v.blob);
        return undefined;
      },
    );
    cache.set(v.blob, h);
  }
  return h;
}

/** The classes a capture is drawn with: function.builtin is drawn as
    hl-function and hl-function-builtin (theme.css). */
export function captureClass(name: CaptureName): string {
  const parts = name.split(".");
  return parts.map((_, i) => `hl-${parts.slice(0, i + 1).join("-")}`).join(" ");
}
