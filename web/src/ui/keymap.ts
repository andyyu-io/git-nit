import { createSignal, onCleanup } from "solid-js";
import type * as A from "../api";
import * as client from "../lib/client";

export type Action = A.KeyAction["kind"];

/** What each action does, as the help lists it, in the keymap's order. */
export const actionText: Record<Action, string> = {
  Next_file: "Next file",
  Previous_file: "Previous file",
  Next_hunk: "Next hunk",
  Previous_hunk: "Previous hunk",
  Toggle_file: "Collapse or expand the current file",
  Toggle_viewed: "Mark the current file viewed, or not",
  Filter_files: "Filter files",
  Conversation_tab: "Conversation tab",
  Commits_tab: "Commits tab",
  Files_tab: "Files changed tab",
  Help: "Show or hide this list",
};

type Handlers = Partial<Record<Action, () => void>>;

const [keymap, setKeymap] = createSignal<A.Keymap>({ bindings: [] });
const [layers, setLayers] = createSignal<readonly Handlers[]>([]);

/** Every action and its key, as the server read them from git config. */
export const bindings = () => keymap().bindings;

/** Handles actions while the calling component is mounted; a component
    mounted later takes an action from one mounted earlier. */
export function useActions(handlers: Handlers): void {
  setLayers((ls) => [...ls, handlers]);
  onCleanup(() => setLayers((ls) => ls.filter((l) => l !== handlers)));
}

function handler(action: Action): (() => void) | undefined {
  const ls = layers();
  for (let i = ls.length - 1; i >= 0; i--) {
    const h = ls[i]![action];
    if (h) return h;
  }
  return undefined;
}

/** Whether something on the page handles the action now. */
export const available = (action: Action) => handler(action) !== undefined;

const namedKeys: Record<A.NamedKey["kind"], { event: string; label: string }> = {
  Enter: { event: "Enter", label: "Enter" },
  Escape: { event: "Escape", label: "Esc" },
  Tab: { event: "Tab", label: "Tab" },
  Space: { event: " ", label: "Space" },
  Backspace: { event: "Backspace", label: "Backspace" },
  Delete: { event: "Delete", label: "Delete" },
  Up: { event: "ArrowUp", label: "↑" },
  Down: { event: "ArrowDown", label: "↓" },
  Left: { event: "ArrowLeft", label: "←" },
  Right: { event: "ArrowRight", label: "→" },
  Home: { event: "Home", label: "Home" },
  End: { event: "End", label: "End" },
  Page_up: { event: "PageUp", label: "Page Up" },
  Page_down: { event: "PageDown", label: "Page Down" },
};

/** The physical key a letter or digit is on, for when ctrl, alt or meta
    change what the layout types (alt+j types ∆ on a Mac). */
function keyCode(c: string): string | undefined {
  if (/^[a-z]$/i.test(c)) return `Key${c.toUpperCase()}`;
  if (/^[0-9]$/.test(c)) return `Digit${c}`;
  return undefined;
}

/** A character matches what is typed, which already says whether shift is held. */
function charMatches(c: string, modified: boolean, e: KeyboardEvent): boolean {
  const code = modified ? keyCode(c) : undefined;
  if (code) return e.code === code && e.shiftKey === (c !== c.toLowerCase());
  return e.key === c;
}

function matches(k: A.Key, e: KeyboardEvent): boolean {
  if (k.ctrl !== e.ctrlKey || k.alt !== e.altKey || k.meta !== e.metaKey) return false;
  switch (k.name.kind) {
    case "Char":
      return charMatches(k.name.value, k.ctrl || k.alt || k.meta, e);
    case "Named":
      return k.shift === e.shiftKey && e.key === namedKeys[k.name.value.kind].event;
  }
}

/** The parts of a key as the help shows them, modifiers first. */
export function keyParts(k: A.Key): string[] {
  const parts: string[] = [];
  if (k.ctrl) parts.push("Ctrl");
  if (k.alt) parts.push("Alt");
  if (k.shift) parts.push("Shift");
  if (k.meta) parts.push("Meta");
  switch (k.name.kind) {
    case "Char":
      parts.push(k.name.value);
      break;
    case "Named":
      parts.push(namedKeys[k.name.value.kind].label);
      break;
  }
  return parts;
}

/** Whether keys pressed go to an element that takes text. */
function takesText(target: EventTarget | null): target is HTMLElement {
  if (!(target instanceof HTMLElement)) return false;
  return target.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(target.tagName);
}

function onKeyDown(e: KeyboardEvent) {
  if (e.defaultPrevented || e.isComposing) return;
  if (takesText(e.target)) {
    if (e.key === "Escape") e.target.blur();
    return;
  }
  const binding = bindings().find((b) => matches(b.key, e));
  const h = binding && handler(binding.action.kind);
  if (!h) return;
  e.preventDefault();
  h();
}

/** Loads the keymap and starts dispatching keys pressed on the page. */
export async function start(): Promise<void> {
  setKeymap(await client.keymap());
  window.addEventListener("keydown", onKeyDown);
}

/** Whether no key is held that has a click or a key do something else. */
export const isPlain = (e: MouseEvent | KeyboardEvent) => !(e.metaKey || e.ctrlKey || e.shiftKey || e.altKey);
