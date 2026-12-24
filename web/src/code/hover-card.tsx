import { createEffect, createSignal, For, on, onCleanup, onMount, Show } from "solid-js";
import type * as A from "../api";
import { docsOf, placeCard } from "./hover";
import { CodeBlock, Markdown } from "./markdown";
import { pointed } from "./pointing";

/** How long the pointer rests on a name before its card opens, and how long
    the card stays once it leaves, which is time to move into the card, in ms. */
const opensAfter = 300;
const closesAfter = 150;

type Shown = { docs: readonly A.SymbolDocs[]; name: DOMRect };

/** What the name under the pointer is: its signature and documentation. One
    serves the whole page. */
export function HoverCard() {
  const [shown, setShown] = createSignal<Shown>();
  const [inside, setInside] = createSignal(false);
  let cancel = () => {};
  createEffect(
    on([pointed, inside], ([at, isInside]) => {
      if (isInside) return;
      let wanted = true;
      const name = at?.range.getBoundingClientRect();
      const change = async () => {
        const docs = at ? await docsOf(at) : [];
        if (wanted) setShown(name && docs.length > 0 ? { docs, name } : undefined);
      };
      const timer = window.setTimeout(() => void change(), at ? opensAfter : closesAfter);
      cancel = () => {
        wanted = false;
        window.clearTimeout(timer);
      };
      onCleanup(cancel);
    }),
  );
  const close = () => {
    cancel();
    setInside(false);
    setShown(undefined);
  };
  onMount(() => {
    const onOutside = (e: Event) => {
      if (!(e.target instanceof Element && e.target.closest(".hover-card"))) close();
    };
    const onKeyDown = () => {
      if (!inside()) close();
    };
    window.addEventListener("scroll", onOutside, { capture: true, passive: true });
    window.addEventListener("pointerdown", onOutside, { capture: true });
    window.addEventListener("keydown", onKeyDown, { capture: true });
    onCleanup(() => {
      window.removeEventListener("scroll", onOutside, { capture: true });
      window.removeEventListener("pointerdown", onOutside, { capture: true });
      window.removeEventListener("keydown", onKeyDown, { capture: true });
    });
  });
  return (
    <Show when={shown()} keyed>
      {(s) => <Card shown={s} onInside={setInside} />}
    </Show>
  );
}

function Card(props: { shown: Shown; onInside: (inside: boolean) => void }) {
  let card!: HTMLDivElement;
  onMount(() => {
    const window_ = { width: document.documentElement.clientWidth, height: window.innerHeight };
    const { left, top } = placeCard(props.shown.name, card.getBoundingClientRect(), window_);
    card.style.left = `${left}px`;
    card.style.top = `${top}px`;
  });
  return (
    <div
      ref={card}
      class="hover-card"
      role="tooltip"
      onMouseEnter={() => props.onInside(true)}
      onMouseLeave={() => props.onInside(false)}
    >
      <For each={props.shown.docs}>
        {(docs) => (
          <div class="hover-symbol">
            <Show when={docs.signature}>{(s) => <CodeBlock text={s().text} language={s().language} />}</Show>
            <Show when={docs.documentation}>{(source) => <Markdown source={source()} />}</Show>
          </div>
        )}
      </For>
    </div>
  );
}
