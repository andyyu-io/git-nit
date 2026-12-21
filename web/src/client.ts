import * as A from "./api";

/** An error the server answered with: its stable code and its message. */
export class ApiError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

type Method = "GET" | "POST" | "PATCH" | "DELETE";

async function call<T>(
  method: Method,
  path: string,
  read: (json: unknown) => T,
  body?: unknown,
): Promise<T> {
  const response = await fetch(path, {
    method,
    headers: body === undefined ? {} : { "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const json: unknown = await response.json();
  if (!response.ok) {
    const e = json as { error: string; message: string };
    throw new ApiError(response.status, e.error, e.message);
  }
  return read(json);
}

const list =
  <T>(read: (x: unknown) => T) =>
  (json: unknown): T[] =>
    (json as unknown[]).map(read);

export const me = () => call("GET", "/api/me", A.readAuthor);

export const reviews = (state?: A.ReviewState) =>
  call(
    "GET",
    state ? `/api/reviews?state=${A.writeReviewState(state)}` : "/api/reviews",
    list(A.readReviewSummary),
  );

export const review = (id: A.ReviewId) =>
  call("GET", `/api/reviews/${id}`, A.readReviewDetail);

const range = (from: A.Oid, to: A.Oid) => `from=${from}&to=${to}`;

export const commits = (from: A.Oid, to: A.Oid) =>
  call("GET", `/api/commits?${range(from, to)}`, list(A.readCommit));

export const diff = (from: A.Oid, to: A.Oid) =>
  call("GET", `/api/diff?${range(from, to)}`, A.readDiff);

export const latestEvent = () =>
  call("GET", "/api/events/latest", A.readEventPage);

export const events = (after: A.EventSeq, limit?: number) =>
  call(
    "GET",
    `/api/events?after=${after}${limit === undefined ? "" : `&limit=${limit}`}`,
    A.readEventPage,
  );
