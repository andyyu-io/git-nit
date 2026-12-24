import { createMemo, createResource } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";
import { fileBlobs, isViewed } from "./viewed";
import { filePath } from "../code/diffs";
import { retry } from "../lib/retry";
import type { Viewing } from "../diff/viewed-files";

/** How long to wait before ticking or unticking a file again after the request fails, in ms. */
const retryDelays = [250, 500];

/** The files of a review you have viewed, and how to tick them; absent until they are read. */
export function createViewing(review: () => A.ReviewDetail): () => Viewing | undefined {
  const [viewed, { mutate: setViewed }] = createResource(() => review().id, client.viewed);
  return createMemo(() => {
    const v = viewed.latest;
    const { id } = review();
    if (!v || v.review !== id) return undefined;
    const byPath = new Map(v.files.map((f) => [f.path, f]));
    return {
      viewed: (file) => isViewed(byPath, file),
      set: async (file, on) => {
        const path = filePath(file);
        const request = () => (on ? client.markViewed(id, path, fileBlobs(file)) : client.unmarkViewed(id, path));
        setViewed(await retry(request, retryDelays));
      },
    };
  });
}
