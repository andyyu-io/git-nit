import { createMemo, Show } from "solid-js";
import { A as Link, useLocation, useSearchParams } from "@solidjs/router";
import { DiffView } from "../diff/diff-view";
import type { ParsedFile } from "../code/diffs";
import { diffRange, withParam, type Range } from "../lib/links";
import { useReview, type Rebased } from "./review-page";
import { fromBase } from "./patchsets";
import { shortOid } from "../lib/format";
import { currentLines } from "../threads/threads";
import { Message } from "../ui/ui";

/** Whether the files that came from a moved base alone are drawn. */
type BaseFiles = "hidden" | "shown";

/** What a link asks for with ?base=; hidden when it doesn't say. */
function baseFiles(param: string | string[] | undefined): BaseFiles {
  switch (param) {
    case "shown":
      return "shown";
    case undefined:
    case "hidden":
      return "hidden";
    default:
      console.warn("unknown base files in the URL", param);
      return "hidden";
  }
}

export function Files() {
  const { review, shown, shownLatest, rebased, drafting, viewing } = useReview();
  const [search] = useSearchParams();
  const diff = () => shown().diff;
  /** The files to draw, the commits they are compared between, and how many
      from a moved base are left out; absent until read. */
  const drawn = createMemo((): { files: ParsedFile[]; range: Range; hidden: number } | undefined => {
    const fs = shown().files();
    const d = diff().latest;
    if (!fs || !d) return undefined;
    const range = diffRange(d);
    const r = rebased();
    if (!r) return { files: fs, range, hidden: 0 };
    const t = r.touched();
    if (!t) return undefined;
    const authored = fs.filter((p) => !fromBase(p.file, t));
    const files = baseFiles(search.base) === "shown" ? fs : authored;
    return { files, range, hidden: fs.length - authored.length };
  });
  /** Threads are drawn on the latest patchset's diff, where their lines are. */
  const threads = () => (shownLatest() ? review().threads.filter((t) => currentLines(t) !== undefined) : []);
  return (
    <>
      <Show when={diff().error}>
        <p class="error">
          <Message text={String(diff().error)} />
        </p>
      </Show>
      <Show when={rebased()}>{(r) => <BaseNotice rebased={r()} fromBase={drawn()?.hidden} />}</Show>
      <Show when={drawn()}>{(d) => (
          <DiffView
            files={d().files}
            range={d().range}
            threads={threads()}
            drafting={shownLatest() ? drafting() : undefined}
            viewing={shownLatest() ? viewing() : undefined}
          />
        )}</Show>
    </>
  );
}

/** Above a comparison of two patchsets whose bases differ: says the base
    moved, and hides or shows the files that came from it alone. */
function BaseNotice(props: { rebased: Rebased; fromBase: number | undefined }) {
  const location = useLocation();
  const [search] = useSearchParams();
  const shown = () => baseFiles(search.base) === "shown";
  const files = (n: number) => (n === 1 ? "1 file" : `${n} files`);
  return (
    <div class="base-notice">
      <span>
        The base moved between patchset {props.rebased.from.n} and patchset {props.rebased.to.n}, from{" "}
        <code class="oid">{shortOid(props.rebased.from.base)}</code> to{" "}
        <code class="oid">{shortOid(props.rebased.to.base)}</code>, as a rebase does.{" "}
        <Show when={props.fromBase}>
          {(n) => (
            <>
              {files(n())} changed only in the base {n() === 1 ? "is" : "are"} {shown() ? "shown" : "hidden"}.
            </>
          )}
        </Show>
      </span>
      <Show when={props.fromBase}>
        <Link href={withParam(location, "base", shown() ? undefined : "shown")}>
          {shown() ? "Hide them" : "Show them"}
        </Link>
      </Show>
    </div>
  );
}
