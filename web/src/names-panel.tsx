import { createEffect, createSignal, on, onCleanup, onMount, Show } from "solid-js";
import { useLocation } from "@solidjs/router";
import { goToDefinition, lookUp, type Answer, type CodePage } from "./look-up";
import { panelHeight, place, type Placement } from "./names";
import { NamesList } from "./names-list";
import { mark, type Pointed } from "./pointing";

/** Where a name is on the page, in px from the page's top left. */
type PagePlace = { left: number; top: number; bottom: number };

type Panel = { name: string; at: Pointed; box: PagePlace; page: CodePage; answer: Answer };

const [panel, setPanel] = createSignal<Panel>();

/** Counts the names clicked and what closes the panel, so an answer that
    comes after a later one is dropped. */
let turn = 0;

function close() {
  turn++;
  mark("name-open", undefined);
  setPanel(undefined);
}

/** The first row a range is drawn on. */
function placeOf(range: Range): PagePlace {
  const rect = range.getClientRects()[0]!;
  return {
    left: rect.left + window.scrollX,
    top: rect.top + window.scrollY,
    bottom: rect.bottom + window.scrollY,
  };
}

async function open(at: Pointed, page: CodePage): Promise<void> {
  const box = placeOf(at.range);
  const name = at.range.toString();
  const mine = ++turn;
  mark("name-open", at.range);
  const answer = await lookUp(at);
  if (mine === turn) setPanel({ name, at, box, page, answer });
}

async function go(at: Pointed, page: CodePage): Promise<void> {
  const went = await goToDefinition(at, page).catch(() => false);
  if (!went) await open(at, page);
}

const onMac = /^Mac/.test(navigator.platform);

/** What a click on a name asks for, by the keys held: as in VS Code, cmd, or
    ctrl off macOS, goes to the definition. */
function wanted(e: MouseEvent): "look up" | "go to definition" | undefined {
  const [command, other] = onMac ? [e.metaKey, e.ctrlKey] : [e.ctrlKey, e.metaKey];
  if (other || e.shiftKey || e.altKey) return undefined;
  return command ? "go to definition" : "look up";
}

/** Handles a click on a name of a page. */
export function clickName(e: MouseEvent, at: Pointed, page: CodePage): void {
  switch (wanted(e)) {
    case "look up":
      return void open(at, page);
    case "go to definition":
      return void go(at, page);
    case undefined:
      return;
  }
}

/** Shows where the name last clicked is defined and used, over the page. */
export function NamesPanel() {
  const location = useLocation();
  createEffect(on(() => [location.pathname, location.search, location.hash], close, { defer: true }));
  return (
    <Show when={panel()} keyed>
      {(p) => <Box panel={p} />}
    </Show>
  );
}

function Box(props: { panel: Panel }) {
  const { name, at, box, page, answer } = props.panel;
  let element!: HTMLDivElement;
  let list!: HTMLDivElement;
  const [placement, setPlacement] = createSignal<Placement>({ side: "below", maxHeight: panelHeight });
  const [left, setLeft] = createSignal(box.left);
  const before = document.activeElement;
  /** Puts the focus back where it was, if the panel still has it. */
  const dismiss = () => {
    const had = element.contains(document.activeElement);
    close();
    if (had && before instanceof HTMLElement) before.focus({ preventScroll: true });
  };
  const onPointerDown = (e: PointerEvent) => {
    if (!(e.target instanceof Node && element.contains(e.target))) close();
  };
  onMount(() => {
    const shown = { top: box.top - window.scrollY, bottom: box.bottom - window.scrollY };
    setPlacement(place(shown, element.offsetHeight, window.innerHeight));
    const right = window.scrollX + document.documentElement.clientWidth - 8;
    setLeft(Math.max(8, Math.min(box.left, right - element.offsetWidth)));
    list.focus({ preventScroll: true });
    window.addEventListener("pointerdown", onPointerDown, { capture: true });
    onCleanup(() => window.removeEventListener("pointerdown", onPointerDown, { capture: true }));
  });
  const top = () => {
    switch (placement().side) {
      case "below":
        return { top: `${box.bottom + 4}px` };
      case "above":
        return { top: `${box.top - 4}px`, transform: "translateY(-100%)" };
    }
  };
  return (
    <div
      ref={element}
      class="names-panel"
      role="dialog"
      aria-label={`Where ${name} is defined and used`}
      style={{ left: `${left()}px`, "max-height": `${placement().maxHeight}px`, ...top() }}
      onKeyDown={(e) => {
        if (e.key !== "Escape") return;
        e.preventDefault();
        dismiss();
      }}
      onFocusOut={(e) => {
        if (e.relatedTarget instanceof Node && !element.contains(e.relatedTarget)) close();
      }}
    >
      <NamesList ref={(el) => (list = el)} answer={answer} from={at.spot} page={page} onFollow={dismiss} />
    </div>
  );
}
