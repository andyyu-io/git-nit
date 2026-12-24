import type * as A from "../api";
import * as client from "../lib/client.ts";
import { memo } from "../lib/memo.ts";
import { positionOf } from "./names.ts";
import type { Pointed } from "./pointing";

type Box = { left: number; top: number; bottom: number };
type Size = { width: number; height: number };

/** How far a card is from its name, and from the window's sides, in px. */
const gap = 4;
const margin = 8;

/** Where a card goes in the window: above its name, or below it when there
    is no room above, and never past the window's right side. */
export function placeCard(name: Box, card: Size, window: Size): { left: number; top: number } {
  const above = name.top - gap - card.height;
  return {
    left: Math.max(margin, Math.min(name.left, window.width - margin - card.width)),
    top: above >= margin ? above : name.bottom + gap,
  };
}

const readDocs = memo(
  ({ symbols: { index, symbols } }: Pointed) => [index.commit, index.indexedAt, ...symbols].join(" "),
  (at): Promise<readonly A.SymbolDocs[]> => client.hover(at.spot.commit, at.spot.path, positionOf(at)),
);

/** What the index says a name is, asked once for each set of symbols; nothing if it can't be read. */
export async function docsOf(at: Pointed): Promise<readonly A.SymbolDocs[]> {
  try {
    return await readDocs(at);
  } catch (e) {
    console.warn("couldn't read what a name is", at.spot.path, e);
    return [];
  }
}
