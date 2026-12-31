import { createSignal } from "solid-js";
import type * as A from "../api";
import * as client from "./client";

const pollMs = 1500;

const [latest, setLatest] = createSignal<A.LoggedEvent | undefined>();
const [isConnected, setConnected] = createSignal(true);

/** Whether the last poll of the event log reached the server. */
export const connected = isConnected;

/** The last event seen in the repository, so views can refetch when it moves. */
export const lastEvent = latest;

/** The review an event is about. */
export function eventReview(e: A.Event): A.ReviewId {
  switch (e.kind) {
    case "Patchset":
      return e.value.review;
    case "Batch":
      return e.value.review;
    case "Review_comment":
      return e.value.review;
    case "Closed":
      return e.value.review;
    case "Synced":
      return e.value.review;
  }
}

let viewing: A.ReviewId | undefined;

/** Says which review's page is open, if one is, so the server keeps its pull
    request up to date more often. */
export function setViewing(review: A.ReviewId | undefined): void {
  viewing = review;
}

async function poll(after: A.EventSeq): Promise<never> {
  for (;;) {
    await new Promise((resolve) => setTimeout(resolve, pollMs));
    try {
      const page = await client.events(after, viewing);
      after = page.as_of;
      for (const e of page.events) setLatest(e);
      setConnected(true);
    } catch (e) {
      setConnected(false);
      console.warn("polling events failed", e);
    }
  }
}

/** Starts following the event log from where it is now. Call before the
    first load, so nothing between the load and the first poll is missed. */
export async function start(): Promise<void> {
  const page = await client.latestEvent();
  void poll(page.as_of);
}
