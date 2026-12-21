import type * as A from "./api";
import lock from "./grammars.lock.json";

/** Where the grammars are served from, by the SHA-256 of each file
    (web/grammars/publish.sh). */
const grammarsUrl: string = import.meta.env.VITE_GRAMMARS_URL ?? "https://git-nit.andyyu.io/grammars";

/** A file's captures: on each line (0-based), runs of [start, end, name]
    with columns in UTF-16 units and the name an index into names. */
export type Highlights = { names: string[]; lines: [number, number, number][][] };

export type Request = { id: number; blob: A.BlobId; wasm: string; highlights: string };
export type Response =
  | { id: number; kind: "done"; highlights: Highlights }
  | { id: number; kind: "skipped" }
  | { id: number; kind: "failed"; error: string };

type Grammar = { extensions: string[]; wasm: string; highlights: string };

const byExtension = new Map<string, Grammar>();
for (const g of Object.values(lock as Record<string, Grammar>)) for (const e of g.extensions) byExtension.set(e, g);

function grammarOf(path: string): Grammar | undefined {
  const name = path.slice(path.lastIndexOf("/") + 1);
  const dot = name.lastIndexOf(".");
  return dot < 0 ? undefined : byExtension.get(name.slice(dot + 1).toLowerCase());
}

let worker: Worker | undefined;
let nextId = 0;
const pending = new Map<number, (h: Highlights | undefined) => void>();
const cache = new Map<A.BlobId, Promise<Highlights | undefined>>();

function start(): Worker {
  const w = new Worker(new URL("./highlight-worker.ts", import.meta.url), { type: "module" });
  w.onmessage = (e: MessageEvent<Response>) => {
    const r = e.data;
    const resolve = pending.get(r.id);
    pending.delete(r.id);
    switch (r.kind) {
      case "done":
        return resolve?.(r.highlights);
      case "skipped":
        return resolve?.(undefined);
      case "failed":
        console.warn("highlighting failed", r.error);
        return resolve?.(undefined);
    }
  };
  return w;
}

/** The highlights of a file version, or undefined when its language has no
    grammar or highlighting failed. Cached by blob, which never changes. */
export function highlights(v: A.FileVersion): Promise<Highlights | undefined> {
  const g = grammarOf(v.path);
  if (!g) return Promise.resolve(undefined);
  let h = cache.get(v.blob);
  if (!h) {
    worker ??= start();
    const id = nextId++;
    const w = worker;
    h = new Promise((resolve) => {
      pending.set(id, resolve);
      const req: Request = {
        id,
        blob: v.blob,
        wasm: `${grammarsUrl}/${g.wasm}.wasm`,
        highlights: `${grammarsUrl}/${g.highlights}.scm`,
      };
      w.postMessage(req);
    });
    cache.set(v.blob, h);
  }
  return h;
}

/** The classes a capture is drawn with: "function.builtin" is drawn as
    hl-function and hl-function-builtin. */
export function captureClass(name: string): string {
  const parts = name.split(".");
  return parts.map((_, i) => `hl-${parts.slice(0, i + 1).join("-")}`).join(" ");
}
