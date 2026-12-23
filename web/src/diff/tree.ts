/** Files as a tree of directories, in the order the files come. */

type Dir<T> = { kind: "dir"; name: string; children: Node<T>[]; dirs: Map<string, Dir<T>> };
type Node<T> = Dir<T> | { kind: "file"; name: string; leaf: T };

/** A line of the tree as drawn. A directory with one directory in it is drawn
    as one line, "a/b". */
export type TreeRow<T> =
  | { kind: "dir"; name: string; path: string; depth: number }
  | { kind: "file"; name: string; leaf: T; depth: number };

const emptyDir = <T>(name: string): Dir<T> => ({ kind: "dir", name, children: [], dirs: new Map() });

function subdir<T>(parent: Dir<T>, name: string): Dir<T> {
  const found = parent.dirs.get(name);
  if (found) return found;
  const made = emptyDir<T>(name);
  parent.dirs.set(name, made);
  parent.children.push(made);
  return made;
}

function build<T>(files: readonly { path: string; leaf: T }[]): Dir<T> {
  const root = emptyDir<T>("");
  for (const { path, leaf } of files) {
    const parts = path.split("/");
    const name = parts.pop()!;
    const dir = parts.reduce(subdir, root);
    dir.children.push({ kind: "file", name, leaf });
  }
  return root;
}

/** A directory and the directories it has as only child, merged. */
function chain<T>(d: Dir<T>): { names: string[]; last: Dir<T> } {
  const names = [d.name];
  let last = d;
  while (last.children.length === 1) {
    const only = last.children[0]!;
    if (only.kind === "file") break;
    last = only;
    names.push(only.name);
  }
  return { names, last };
}

/** The rows of the tree of [files], leaving out what is inside a directory in
    [collapsed], which holds directories' paths. */
export function treeRows<T>(
  files: readonly { path: string; leaf: T }[],
  collapsed: ReadonlySet<string>,
): TreeRow<T>[] {
  const rows: TreeRow<T>[] = [];
  const walk = (d: Dir<T>, prefix: string, depth: number) => {
    for (const child of d.children) {
      switch (child.kind) {
        case "file":
          rows.push({ kind: "file", name: child.name, leaf: child.leaf, depth });
          break;
        case "dir": {
          const { names, last } = chain(child);
          const name = names.join("/");
          const path = prefix + name;
          rows.push({ kind: "dir", name, path, depth });
          if (!collapsed.has(path)) walk(last, `${path}/`, depth + 1);
          break;
        }
      }
    }
  };
  walk(build(files), "", 0);
  return rows;
}
