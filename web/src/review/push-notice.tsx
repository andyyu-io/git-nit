import { createEffect, createSignal, on, Show } from "solid-js";
import { A as Link } from "@solidjs/router";
import type * as A from "../api";
import * as links from "../lib/links";
import { CloseIcon } from "../ui/icons";
import { betweenRange, latestPatchset, patchset, pushed } from "./patchsets";
import { useReview } from "./review-data";

/** Says that patchsets were pushed since the page was opened, or since it last
    said so, over a corner of the page so that it moves nothing. */
export function PushNotice() {
  const { review } = useReview();
  /** The patchset shown before the first of those pushes. */
  const [since, setSince] = createSignal<A.PatchsetNo>();
  const dismiss = () => setSince(undefined);
  createEffect(
    on(
      () => ({ id: review().id, latest: review().latest_patchset }),
      (now, before) => {
        if (before?.id !== now.id) dismiss();
        else if (now.latest > before.latest) setSince((n) => n ?? before.latest);
      },
    ),
  );
  return (
    <div class="push-notice" role="status">
      <Show when={since()}>
        {(n) => (
          <div class="push-notice-card">
            <span>{pushed(n(), review().latest_patchset)}</span>
            <Link
              href={links.files(review().id, betweenRange(patchset(review(), n()), latestPatchset(review())))}
              onClick={dismiss}
            >
              See what changed
            </Link>
            <button class="icon-button" title="Dismiss" aria-label="Dismiss" onClick={dismiss}>
              <CloseIcon />
            </button>
          </div>
        )}
      </Show>
    </div>
  );
}
