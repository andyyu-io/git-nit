import type * as A from "../api";
import * as client from "./client";
import { memo } from "./memo";

/** A blob's text, fetched once for everything that needs it (highlighting,
    expanding context) and kept, since a blob never changes. */
export const blobText = memo((blob: A.BlobId) => blob, client.blob);
