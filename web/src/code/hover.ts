import type * as A from "../api";
import * as client from "../lib/client.ts";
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

const answers = new Map<string, Promise<readonly A.SymbolDocs[]>>();

/** What the index says a name is, asked once for each set of symbols. */
export function docsOf({ spot, character, symbols: { index, symbols } }: Pointed): Promise<readonly A.SymbolDocs[]> {
  const key = [index.commit, index.indexedAt, ...symbols].join(" ");
  const known = answers.get(key);
  if (known) return known;
  const answer = client.hover(spot.commit, spot.path, positionOf({ spot, character })).catch((e: unknown) => {
    console.warn("couldn't read what a name is", spot.path, e);
    answers.delete(key);
    return [];
  });
  answers.set(key, answer);
  return answer;
}
