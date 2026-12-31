import { createContext, createEffect, createMemo, For, useContext } from "solid-js";
import type * as A from "../api";
import type { Sources } from "../code/sources";
import { Text } from "../code/text";

/** The files of the commit that threads started on one side of a patchset
    quote; undefined until the page knows of the patchset. */
export type QuotedFrom = (patchset: A.PatchsetNo, side: A.Side) => Sources | undefined;

export const QuotedFromContext = createContext<QuotedFrom>();

/** What a thread quotes, and where it is from. */
export type Quote = { path: string; side: A.Side; line_start: number; quoted: string };

/** The lines a thread was started on, as they were then. They show plain until
    their whole file is coloured, as they can start inside a comment or string.
    Those of a thread that was started on no patchset here stay plain. */
export function Quoted(props: { of: Quote; patchset: A.PatchsetNo | undefined }) {
  const quotedFrom = useContext(QuotedFromContext);
  if (!quotedFrom) throw new Error("a quote drawn outside a review page");
  const sources = createMemo(() =>
    props.patchset === undefined ? undefined : quotedFrom(props.patchset, props.of.side),
  );
  createEffect(() => void sources()?.read(props.of.path));
  const colours = () => {
    const source = sources()?.get(props.of.path);
    switch (source?.kind) {
      case "read":
        return source.colours;
      case "failed":
      case undefined:
        return undefined;
    }
  };
  const lines = () => props.of.quoted.replace(/\n$/, "").split("\n");
  return (
    <div class="quoted">
      <For each={lines()}>
        {(text, i) => {
          const line = () => props.of.line_start + i();
          return (
            <div class="quoted-line">
              <span class="no">{line()}</span>
              <Text text={text} highlights={colours()} line={line()} />
            </div>
          );
        }}
      </For>
    </div>
  );
}
