import { lineOffset, pieceAt, type Name } from "./names";

type Caret = { node: Node; offset: number };

function caretAt(x: number, y: number): Caret | undefined {
  const position = document.caretPositionFromPoint?.(x, y);
  if (position) return { node: position.offsetNode, offset: position.offset };
  const range = document.caretRangeFromPoint?.(x, y);
  return range ? { node: range.startContainer, offset: range.startOffset } : undefined;
}

/** A line as it is drawn: the text nodes in its element. */
export class DrawnLine {
  private readonly nodes: Text[] = [];
  private readonly pieces: string[];
  private readonly length: number;
  constructor(element: HTMLElement) {
    const walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
    while (walker.nextNode()) this.nodes.push(walker.currentNode as Text);
    this.pieces = this.nodes.map((n) => n.data);
    this.length = this.pieces.reduce((n, p) => n + p.length, 0);
  }

  /** Where a name is in the document. */
  range({ start, end }: Name): Range {
    const from = pieceAt(this.pieces, start);
    const last = pieceAt(this.pieces, Math.min(end, this.length) - 1);
    const range = document.createRange();
    range.setStart(this.nodes[from.piece]!, from.offset);
    range.setEnd(this.nodes[last.piece]!, last.offset + 1);
    return range;
  }

  /** The character drawn at a point, which the caret nearest it is before or after. */
  characterAt(x: number, y: number): number | undefined {
    const caret = caretAt(x, y);
    const piece = caret ? this.nodes.indexOf(caret.node as Text) : -1;
    if (!caret || piece < 0) return undefined;
    const after = lineOffset(this.pieces, { piece, offset: caret.offset });
    return [after, after - 1].find((i) => {
      if (i < 0 || i >= this.length) return false;
      const rects = [...this.range({ start: i, end: i + 1 }).getClientRects()];
      return rects.some((r) => r.left <= x && x <= r.right);
    });
  }
}
