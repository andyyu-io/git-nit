import type * as A from "../api";
import * as client from "./client";

const cache = new Map<A.BlobId, Promise<string>>();

/** A blob's text, fetched once for everything that needs it (highlighting,
    expanding context) and kept, since a blob never changes. A failed fetch is
    forgotten, to be tried again. */
export function blobText(blob: A.BlobId): Promise<string> {
  let text = cache.get(blob);
  if (!text) {
    text = client.blob(blob);
    text.catch(() => cache.delete(blob));
    cache.set(blob, text);
  }
  return text;
}
