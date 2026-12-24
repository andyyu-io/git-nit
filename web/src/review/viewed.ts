import type * as A from "../api";
import { filePath } from "../code/diffs.ts";

/** The blobs a file has in a diff, as ticking it viewed records them. */
export function fileBlobs(f: A.FileDiff): A.FileBlobs {
  if (f.old && f.new_) return { kind: "Changed", value: { old_blob: f.old.blob, new_blob: f.new_.blob } };
  if (f.new_) return { kind: "Added", value: f.new_.blob };
  if (f.old) return { kind: "Deleted", value: f.old.blob };
  throw new Error("a file diff with neither side");
}

type Sides = { old?: A.BlobId; new_?: A.BlobId };

function sides(b: A.FileBlobs): Sides {
  switch (b.kind) {
    case "Added":
      return { new_: b.value };
    case "Deleted":
      return { old: b.value };
    case "Changed":
      return { old: b.value.old_blob, new_: b.value.new_blob };
  }
}

/** Whether a file of a diff is viewed: ticked, by its path, with the blobs it has in this diff. */
export function isViewed(viewed: ReadonlyMap<string, A.ViewedFile>, f: A.FileDiff): boolean {
  const v = viewed.get(filePath(f));
  if (v === undefined) return false;
  const [ticked, shown] = [sides(v.blobs), sides(fileBlobs(f))];
  return ticked.old === shown.old && ticked.new_ === shown.new_;
}
