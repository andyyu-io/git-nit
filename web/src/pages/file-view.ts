import { choice } from "../lib/choice.ts";
import { isMarkdown } from "../lib/filetype.ts";
import { parseFileLine } from "../lib/links.ts";

/** How a file's page shows it: markdown rendered, or the lines of its source. */
export type FileView = "rendered" | "source";

/** The view a URL asks for with ?view=. Markdown is rendered when it doesn't
    say, unless it names a line, which only the source has. */
export function fileView(path: string, hash: string, param: string | string[] | undefined): FileView {
  if (!isMarkdown(path) || parseFileLine(hash) !== undefined) return "source";
  return choice("file view in the URL", param, ["rendered", "source"]);
}
