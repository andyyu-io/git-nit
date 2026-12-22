import { createMemo, createSignal, onCleanup, onMount } from "solid-js";
import type { DiffMode } from "./diff-rows";

/** What the diff's lines measure on screen, read from hidden lines drawn as
    theirs are: the width a line's text has in each mode, and a character's width. */
type Geometry = { text: Record<DiffMode, number>; ch: number };

const sameGeometry = (a: Geometry | undefined, b: Geometry | undefined) =>
  a?.text.unified === b?.text.unified && a?.text.split === b?.text.split && a?.ch === b?.ch;

/** The characters the probe line holds to measure one character's width. */
const probeLength = 64;

/** Measures how many columns a diff's line has before it wraps, from hidden
    lines that `Probe` draws where the diff does. */
export function createLineWidth(mode: () => DiffMode) {
  let probe!: HTMLDivElement;
  let probeChars!: HTMLSpanElement;
  const probeText: Partial<Record<DiffMode, HTMLSpanElement>> = {};
  const [geometry, setGeometry] = createSignal<Geometry | undefined>(undefined, { equals: sameGeometry });
  const readGeometry = (): Geometry => {
    const inner = (mode: DiffMode) => {
      const el = probeText[mode]!;
      const style = getComputedStyle(el);
      return el.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
    };
    return {
      text: { unified: inner("unified"), split: inner("split") },
      ch: probeChars.getBoundingClientRect().width / probeLength,
    };
  };
  /** The columns a line has before it wraps, once the probe is measured. */
  const columns = createMemo(() => {
    const g = geometry();
    return g && Math.max(1, Math.floor(g.text[mode()] / g.ch));
  });
  onMount(() => {
    setGeometry(readGeometry());
    const resized = new ResizeObserver(() => setGeometry(readGeometry()));
    resized.observe(probe);
    onCleanup(() => resized.disconnect());
  });
  return {
    columns,
    Probe: () => (
      <LineProbe
        probe={(el) => (probe = el)}
        chars={(el) => (probeChars = el)}
        text={(mode, el) => (probeText[mode] = el)}
      />
    ),
  };
}

/** Hidden lines drawn as the diff's are, unified and split, whose text the
    diff measures to know where its lines wrap. */
function LineProbe(props: {
  probe: (el: HTMLDivElement) => void;
  chars: (el: HTMLSpanElement) => void;
  text: (mode: DiffMode, el: HTMLSpanElement) => void;
}) {
  return (
    <div class="line-probe" aria-hidden="true" ref={props.probe}>
      <div class="line">
        <span class="no" />
        <span class="no" />
        <span class="marker" />
        <span class="text" ref={(el) => props.text("unified", el)}>
          <span class="probe-chars" ref={props.chars}>
            {"x".repeat(probeLength)}
          </span>
        </span>
      </div>
      <div class="line split-line">
        <span class="half">
          <span class="no" />
          <span class="marker" />
          <span class="text" ref={(el) => props.text("split", el)} />
        </span>
        <span class="half" />
      </div>
    </div>
  );
}
