import { onCleanup } from "solid-js";

/** Listens for an event until the component, or the effect, that calls this goes. */
export function listen<K extends keyof WindowEventMap>(
  target: Window,
  type: K,
  heard: (e: WindowEventMap[K]) => void,
  options?: AddEventListenerOptions,
): void;
export function listen<K extends keyof DocumentEventMap>(
  target: Document,
  type: K,
  heard: (e: DocumentEventMap[K]) => void,
  options?: AddEventListenerOptions,
): void;
export function listen(
  target: EventTarget,
  type: string,
  heard: (e: never) => void,
  options?: AddEventListenerOptions,
): void {
  const listener = heard as EventListener;
  target.addEventListener(type, listener, options);
  onCleanup(() => target.removeEventListener(type, listener, options));
}

/** Calls `resized` whenever an element's size changes, and once at first, until the component that calls this goes. */
export function onResize(element: Element, resized: () => void): void {
  const observer = new ResizeObserver(resized);
  observer.observe(element);
  onCleanup(() => observer.disconnect());
}
