import { batch, createEffect, createSignal, onCleanup, onMount, type Accessor } from "solid-js";
import type { LineName } from "./links";
import { follow, goToDefinition, lookUp, type Answer, type CodePage, type Went } from "./look-up";
import { scrollToShow, type Asked, type Name, type Spot } from "./names";
import { mark, type Pointed } from "./pointing";

/** A name asked about, and as it is written. */
type AskedName = Asked & { name: Name; text: string };

/** A name looked up in a peek, and what of the answer is being looked at. All
    of it outlives the peek's row, which is only drawn near the window. */
export type Look = {
  at: AskedName;
  /** Absent until it is known. */
  answer: Accessor<Answer | undefined>;
  /** Which of the answer's entries is selected, from 0. */
  selected: Accessor<number>;
  select: (entry: number) => void;
  /** Where the list and the preview were last scrolled to. */
  scrolled: { list?: number; preview?: { top: number; left: number } };
};

/** The line a peek is under, and the names followed in it, the one shown last. */
type Open = { line: LineName; looks: readonly Look[] };

/** A peek as the browser's history keeps it, to open again. */
export type SavedPeek = { line: LineName; looks: { at: AskedName; selected: number }[] };

/** A page that draws rows of code, one of which can be a peek. */
type Host<Row> = {
  page: () => CodePage;
  rows: () => readonly Row[];
  /** The row a line is in. */
  rowOf: (line: LineName) => Row | undefined;
  /** The row after the peek. */
  below: () => Row | undefined;
  /** The element of the row at an index, while it is drawn. */
  element: (index: number) => HTMLElement | undefined;
};

/** How tall a peek is, in px: always the same, so that nothing in it moves the code around it. */
export const peekHeight = 360;

/** How far the pointer moves, in px, for a click to be the end of a drag. */
const dragged = 4;

const onMac = /^Mac/.test(navigator.platform);

/** What a click on a name asks for, by the keys held: as in VS Code, cmd, or
    ctrl off macOS, goes to the definition. */
function wanted(e: MouseEvent): "look up" | "go to definition" | undefined {
  const [command, other] = onMac ? [e.metaKey, e.ctrlKey] : [e.ctrlKey, e.metaKey];
  if (other || e.shiftKey || e.altKey) return undefined;
  return command ? "go to definition" : "look up";
}

function look(at: AskedName, answered: Answer | undefined, first = 0): Look {
  const [answer, setAnswer] = createSignal(answered);
  const [selected, select] = createSignal(first);
  if (!answered) void lookUp(at).then(setAnswer);
  return { at, answer, selected, select, scrolled: {} };
}

const asked = ({ spot, character, name, range }: Pointed): AskedName => ({ spot, character, name, text: range.toString() });

/** Whether a click is on something that isn't a peek and does nothing of its own. */
const isOutside = (e: MouseEvent) =>
  !e.composedPath().some((on) => on instanceof Element && on.matches(".peek, a, button, input, label, select, textarea"));

const onScreen = (el: HTMLElement) => {
  const { top, bottom } = el.getBoundingClientRect();
  return bottom > 0 && top < window.innerHeight;
};

export type Peek = ReturnType<typeof createPeek>;

/** The one peek of a page: where a name is defined and used, in a row under its line. */
export function createPeek<Row>(host: Host<Row>) {
  const [open, setOpen] = createSignal<Open>();
  /** The name clicked last, until its answer is in. */
  const [pending, setPending] = createSignal<{ line: LineName; name: Name }>();
  /** Counts the names clicked and what closes the peek, so an answer that
      comes after a later one is dropped. */
  let turn = 0;
  /** What opening scrolled the page by to show the peek, and where to. */
  let shown: { by: number; at: number } | undefined;
  /** The click on a name handled last, which the page is told of too. */
  let onName: MouseEvent | undefined;
  /** Where the pointer was last pressed. */
  let pressed = { x: 0, y: 0 };
  /** Whether the peek takes the focus when it is next drawn. */
  let wantsFocus = false;

  const element = (row: Row | undefined) => {
    const index = row === undefined ? -1 : host.rows().indexOf(row);
    return index < 0 ? undefined : host.element(index);
  };
  /** Changes the rows with one of them kept where it is on the screen, but for `by` px. */
  const hold = (row: Row | undefined, by: number, change: () => void) => {
    const top = () => element(row)?.getBoundingClientRect().top;
    const before = top();
    change();
    const after = top();
    const moved = before === undefined || after === undefined ? 0 : after - before;
    if (moved + by !== 0) window.scrollBy({ top: moved + by, behavior: "instant" });
  };
  /** What opening scrolled by, if the page hasn't been scrolled since. */
  const unscrolled = () => (shown && Math.abs(window.scrollY - shown.at) < 1 ? shown.by : 0);
  const show = (line: LineName, before: number) => {
    const row = host.rowOf(line);
    const top = element(row)?.getBoundingClientRect();
    if (!top) return;
    const by = scrollToShow(top.top, top.bottom + peekHeight, window.innerHeight);
    if (by > 0) window.scrollBy({ top: by, behavior: "instant" });
    shown = { by: before + by, at: window.scrollY };
  };
  /** Has any answer still to come dropped. */
  const supersede = () => {
    setPending(undefined);
    return ++turn;
  };
  const drop = () =>
    batch(() => {
      supersede();
      setOpen(undefined);
    });
  const close = () => {
    const now = open();
    if (!now) return drop();
    const line = host.rowOf(now.line);
    const drawn = element(line);
    const back = unscrolled();
    shown = undefined;
    hold(drawn && onScreen(drawn) ? line : host.below(), -back, drop);
  };
  const ask = async (at: AskedName, answered: (look: Look) => void) => {
    const mine = supersede();
    const answer = await lookUp(at);
    if (mine === turn) answered(look(at, answer));
  };
  const openAt = (line: LineName, at: AskedName) => {
    void ask(at, (first) => {
      const before = open()?.line === line ? unscrolled() : 0;
      wantsFocus = true;
      hold(host.rowOf(line), 0, () =>
        batch(() => {
          setPending(undefined);
          setOpen({ line, looks: [first] });
        }),
      );
      show(line, before);
    });
    setPending({ line, name: at.name });
  };
  /** Whether the peek is of this name, whatever has been followed in it. */
  const isOf = (line: LineName, { name }: AskedName) => {
    const o = open();
    return o?.line === line && o.looks[0]!.at.name.start === name.start && o.looks[0]!.at.name.end === name.end;
  };
  const goTo = async (at: AskedName): Promise<Went | undefined> => goToDefinition(at, host.page()).catch(() => undefined);
  /** The code the peek was over is what is gone to, so it closes; another page leaves it to come back to. */
  const went = (where: Went) => {
    switch (where) {
      case "here":
        return close();
      case "away":
        return;
    }
  };
  const push = (at: AskedName) =>
    void ask(at, (next) => {
      wantsFocus = true;
      setOpen((o) => o && { ...o, looks: [...o.looks, next] });
    });

  createEffect(() => {
    if (!open() && !pending()) mark("name-open", undefined);
  });
  onMount(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key !== "Escape" || e.defaultPrevented || e.target !== document.body || !open()) return;
      e.preventDefault();
      close();
    };
    const onClick = (e: MouseEvent) => {
      const selects = e.detail > 1 || Math.hypot(e.clientX - pressed.x, e.clientY - pressed.y) > dragged;
      if (e !== onName && !selects && (open() || pending()) && isOutside(e)) close();
    };
    const usePage = () => {
      wantsFocus = false;
    };
    const onPointerDown = (e: PointerEvent) => {
      pressed = { x: e.clientX, y: e.clientY };
      usePage();
    };
    window.addEventListener("keydown", onKeyDown);
    window.addEventListener("click", onClick);
    window.addEventListener("keydown", usePage, { capture: true });
    window.addEventListener("pointerdown", onPointerDown, { capture: true });
    onCleanup(() => {
      window.removeEventListener("keydown", onKeyDown);
      window.removeEventListener("click", onClick);
      window.removeEventListener("keydown", usePage, { capture: true });
      window.removeEventListener("pointerdown", onPointerDown, { capture: true });
      mark("name-open", undefined);
    });
  });

  const saved = (): SavedPeek | undefined => {
    const o = open();
    return o && { line: o.line, looks: o.looks.map(({ at, selected }) => ({ at, selected: selected() })) };
  };
  return {
    /** The line the peek is under. */
    line: () => open()?.line,
    /** The commit the line's code is of. */
    commit: () => open()?.looks[0]!.at.spot.commit,
    /** The name in a line that a peek is open for, or about to be. */
    nameIn: (line: LineName): Name | undefined => {
      const p = pending();
      if (p) return p.line === line ? p.name : undefined;
      const o = open();
      return o?.line === line ? o.looks[0]!.at.name : undefined;
    },
    look: () => open()?.looks.at(-1),
    /** The name that going back shows. */
    previous: () => open()?.looks.at(-2),
    back: () => {
      supersede();
      wantsFocus = true;
      setOpen((o) => o && (o.looks.length > 1 ? { ...o, looks: o.looks.slice(0, -1) } : o));
    },
    close,
    /** Closes it where the code it is over has gone, with nothing to keep still. */
    drop,
    page: host.page,
    /** Handles a click on a name of a line of the page. */
    click: (e: MouseEvent, pointed: Pointed, line: LineName) => {
      onName = e;
      const at = asked(pointed);
      switch (wanted(e)) {
        case "look up":
          return isOf(line, at) ? close() : openAt(line, at);
        case "go to definition":
          return void goTo(at).then((where) => where ?? openAt(line, at));
        case undefined:
          return;
      }
    },
    /** Handles a click on a name in the preview. */
    clickInside: (e: MouseEvent, pointed: Pointed) => {
      const at = asked(pointed);
      switch (wanted(e)) {
        case "look up":
          return push(at);
        case "go to definition":
          return void goTo(at).then((where) => (where ? went(where) : push(at)));
        case undefined:
          return;
      }
    },
    /** Goes to an entry. */
    follow: (to: Spot) => went(follow(host.page(), to)),
    saved,
    /** Opens a peek kept in the history, or closes the one there is. */
    restore: (to: SavedPeek | undefined) => {
      if (JSON.stringify(to) === JSON.stringify(saved())) return;
      drop();
      shown = undefined;
      wantsFocus = to !== undefined;
      setOpen(to && { line: to.line, looks: to.looks.map(({ at, selected }) => look(at, undefined, selected)) });
    },
    /** Whether to take the focus, once it can. */
    wantsFocus: () => wantsFocus,
    focused: () => {
      wantsFocus = false;
    },
    /** Its row is about to go, with the focus or without. */
    undraw: (focus: "focused" | "not focused") => {
      switch (focus) {
        case "focused":
          wantsFocus = open() !== undefined;
          return;
        case "not focused":
          return;
      }
    },
  };
}
