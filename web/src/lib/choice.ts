/** The option that a URL or local storage names: the first when it names none,
    and also, with a warning, when it names one there isn't. */
export function choice<Option extends string>(
  what: string,
  named: string | string[] | null | undefined,
  options: readonly [Option, ...Option[]],
): Option {
  const found = options.find((o) => o === named);
  if (found === undefined && named !== null && named !== undefined) console.warn(`unknown ${what}`, named);
  return found ?? options[0];
}
