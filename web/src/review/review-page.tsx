import { createEffect, createResource, onCleanup, Show, type ParentProps } from "solid-js";
import { useParams } from "@solidjs/router";
import type * as A from "../api";
import * as client from "../lib/client";
import { eventReview, lastEvent, setViewing } from "../lib/live";
import { QuotedFromContext } from "../threads/quoted";
import { LoadError } from "../ui/ui";
import { createQuotedFrom } from "./quoted-from";
import { createReviewData, ReviewContext } from "./review-data";
import { Header } from "./review-header";
import { keepReview } from "./keep-review";
import { PushNotice } from "./push-notice";
import { readWithDiff } from "./shown";

export function ReviewPage(props: ParentProps) {
  const params = useParams();
  const id = () => Number(params.id);
  createEffect(() => setViewing(id()));
  onCleanup(() => setViewing(undefined));
  const changed = () => {
    const e = lastEvent();
    return { id: id(), seq: e && eventReview(e.event) === id() ? e.seq : undefined };
  };
  const [review, { refetch }] = createResource(changed, async ({ id }, { value }: { value?: A.ReviewDetail }) =>
    keepReview(value, await (value?.id === id ? readWithDiff(id) : client.review(id))),
  );
  return (
    <main class="page">
      <LoadError error={review.error} />
      <Show when={review.latest}>
        {(r) => (
          <Loaded review={r} refresh={() => void refetch()}>
            {props.children}
          </Loaded>
        )}
      </Show>
    </main>
  );
}

function Loaded(props: ParentProps<{ review: () => A.ReviewDetail; refresh: () => void }>) {
  const data = createReviewData(props.review, () => props.refresh());
  return (
    <ReviewContext.Provider value={data}>
      <QuotedFromContext.Provider value={createQuotedFrom(props.review)}>
        <Header />
        {props.children}
        <PushNotice />
      </QuotedFromContext.Provider>
    </ReviewContext.Provider>
  );
}
