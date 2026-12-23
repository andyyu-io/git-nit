/** A stretch of a message, which is code or ordinary words. */
export type Part = { kind: "text" | "code"; text: string };

/** Splits a message where it puts code in backticks, as `Error.message` does.
    A backtick without a pair is text. */
export function parts(message: string): Part[] {
  const out: Part[] = [];
  let at = 0;
  for (const m of message.matchAll(/`([^`]+)`/g)) {
    if (m.index > at) out.push({ kind: "text", text: message.slice(at, m.index) });
    out.push({ kind: "code", text: m[1]! });
    at = m.index + m[0].length;
  }
  if (at < message.length) out.push({ kind: "text", text: message.slice(at) });
  return out;
}
