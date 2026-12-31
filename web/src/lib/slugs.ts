/** Names the headings of a markdown file as GitHub does, for links to them:
    in lower case, without punctuation, spaces as hyphens, and a number after
    one that is taken. */
export function createSlugs(): (heading: string) => string {
  const taken = new Set<string>();
  return (heading) => {
    const slug = heading
      .trim()
      .toLowerCase()
      .replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, "")
      .replaceAll(" ", "-");
    let name = slug;
    for (let n = 1; taken.has(name); n++) name = `${slug}-${n}`;
    taken.add(name);
    return name;
  };
}
