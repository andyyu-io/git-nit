const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

/** The items of a list read again, by key: one that is as it was before is the
    object it was then, so that what draws it isn't made anew. [keepParts] does
    the same for the parts of an item that changed. */
export function keepItems<T>(
  before: readonly T[],
  after: readonly T[],
  keyOf: (item: T) => string | number,
  keepParts: (before: T, after: T) => T = (_, item) => item,
): T[] {
  const had = new Map(before.map((item) => [keyOf(item), item]));
  return after.map((item) => {
    const old = had.get(keyOf(item));
    if (old === undefined) return item;
    return same(old, item) ? old : keepParts(old, item);
  });
}
