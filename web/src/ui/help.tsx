import { createEffect, createSignal, For } from "solid-js";
import { actionText, available, bindings, keyParts, useActions } from "./keymap";

/** The list of keys, shown and hidden by the help action. */
export function KeyHelp() {
  const [open, setOpen] = createSignal(false);
  let dialog!: HTMLDialogElement;
  useActions({ Help: () => setOpen((o) => !o) });
  createEffect(() => {
    if (open() && !dialog.open) dialog.showModal();
    if (!open() && dialog.open) dialog.close();
  });
  return (
    <dialog
      ref={dialog}
      class="key-help"
      onClose={() => setOpen(false)}
      onClick={(e) => {
        if (e.target === dialog) setOpen(false);
      }}
    >
      <div class="key-help-body">
        <h2>Keyboard shortcuts</h2>
        <table>
          <tbody>
            <For each={bindings()}>
              {(b) => (
                <tr classList={{ "key-unavailable": !available(b.action.kind) }}>
                  <td class="key-cell">
                    <For each={keyParts(b.key)}>{(p) => <kbd>{p}</kbd>}</For>
                  </td>
                  <td>{actionText[b.action.kind]}</td>
                </tr>
              )}
            </For>
          </tbody>
        </table>
        <p class="muted key-help-note">
          Set a key in git config, such as <code>git config --global nit.keys.next-file ctrl+down</code>, then
          restart <code>git nit serve</code>.
        </p>
      </div>
    </dialog>
  );
}
