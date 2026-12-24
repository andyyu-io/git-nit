import * as client from "../lib/client";
import * as links from "../lib/links";
import { onlyDefinition, sections, type Section } from "./found";
import { positionOf, type Asked, type Spot } from "./names";
import { Sources } from "./sources";

/** The page a name is on, which entries are followed from. */
export type CodePage = {
  /** How to go to a line on this page; undefined if the page can't show it. */
  jump: (to: Spot) => (() => void) | undefined;
  /** Goes to another page. */
  visit: (href: string) => void;
};

/** What there is to show of a name. */
export type Answer = { kind: "found"; sections: Section[]; sources: Sources } | { kind: "failed"; error: unknown };

const placeOf = ({ spot, character }: Asked) => ({ path: spot.path, line: spot.line, character });

const locate = (at: Asked, query: client.SymbolQuery) =>
  client.locate(at.spot.commit, query, at.spot.path, positionOf(at));

/** How long an answer waits for the first lines it shows, in ms, so that they don't come in after it is drawn. */
const linesWithin = 150;

/** The most lines of an answer that are on screen at first. */
const atFirst = 20;

function firstFiles(found: readonly Section[]): string[] {
  const paths = new Set<string>();
  let lines = 0;
  for (const file of found.flatMap((s) => s.files)) {
    if (lines >= atFirst) break;
    paths.add(file.path);
    lines += file.entries.length;
  }
  return [...paths];
}

/** Asks where a name is defined and used. */
export async function lookUp(at: Asked): Promise<Answer> {
  try {
    const [definition, declaration, implementation, references] = await Promise.all([
      locate(at, "definition"),
      locate(at, "declaration"),
      locate(at, "implementation"),
      locate(at, "references"),
    ]);
    const found = sections({ definition, declaration, implementation, references }, placeOf(at));
    const sources = new Sources(at.spot.commit);
    const first = Promise.all(firstFiles(found).map((path) => sources.read(path)));
    await Promise.race([first, new Promise((resolve) => setTimeout(resolve, linesWithin))]);
    return { kind: "found", sections: found, sources };
  } catch (error) {
    return { kind: "failed", error };
  }
}

/** Where following something went: to a line of the same page, or to another page. */
export type Went = "here" | "away";

/** Goes to a line, on this page if it is drawn there, else on its file's. */
export function follow(page: CodePage, to: Spot): Went {
  const jump = page.jump(to);
  if (jump) {
    jump();
    return "here";
  }
  page.visit(links.file(to.commit, to.path, to.line));
  return "away";
}

/** Goes to a name's definition; undefined if it has none to go to, or several. */
export async function goToDefinition(at: Asked, page: CodePage): Promise<Went | undefined> {
  const to = onlyDefinition(await locate(at, "definition"), placeOf(at));
  return to && follow(page, { commit: at.spot.commit, path: to.path, line: to.range.start.line });
}
