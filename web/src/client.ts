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

type Method = "GET" | "POST" | "PUT" | "PATCH" | "DELETE";

async function failure(response: Response): Promise<ApiError> {
  const e = (await response.json()) as { error: string; message: string };
  return new ApiError(response.status, e.error, e.message);
}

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
  if (!response.ok) throw await failure(response);
  return read(await response.json());
}

const list =
  <T>(read: (x: unknown) => T) =>
  (json: unknown): T[] =>
    (json as unknown[]).map(read);

export const me = () => call("GET", "/api/me", A.readAuthor);

export const authors = () => call("GET", "/api/authors", list(A.readAuthor));

export const reviews = (state?: A.ReviewState) =>
  call(
    "GET",
    state ? `/api/reviews?state=${A.writeReviewState(state)}` : "/api/reviews",
    list(A.readReviewSummary),
  );

export const requestReview = (request: A.ReviewRequest) =>
  call("POST", "/api/reviews", A.readReview, A.writeReviewRequest(request));

export const review = (id: A.ReviewId) =>
  call("GET", `/api/reviews/${id}`, A.readReviewDetail);

const range = (from: A.Oid, to: A.Oid) => `from=${from}&to=${to}`;

export const commits = (from: A.Oid, to: A.Oid) =>
  call("GET", `/api/commits?${range(from, to)}`, list(A.readCommit));

export const branches = () => call("GET", "/api/branches", list(A.readBranch));

export const branch = (name: string) =>
  call("GET", `/api/branches/${name.split("/").map(encodeURIComponent).join("/")}`, A.readBranchDetail);

export const commit = (oid: A.Oid) => call("GET", `/api/commits/${oid}`, A.readCommit);

export const diff = (from: A.Oid, to: A.Oid) =>
  call("GET", `/api/diff?${range(from, to)}`, A.readDiff);

/** A file's contents, read as UTF-8. */
export async function blob(b: A.BlobId): Promise<string> {
  const response = await fetch(`/api/blobs/${b}`);
  if (!response.ok) throw await failure(response);
  return response.text();
}

export const keymap = () => call("GET", "/api/keymap", A.readKeymap);

export const latestEvent = () =>
  call("GET", "/api/events/latest", A.readEventPage);

export const events = (after: A.EventSeq, limit?: number) =>
  call(
    "GET",
    `/api/events?after=${after}${limit === undefined ? "" : `&limit=${limit}`}`,
    A.readEventPage,
  );

export const patchReview = (id: A.ReviewId, patch: A.ReviewPatch) =>
  call("PATCH", `/api/reviews/${id}`, A.readReview, A.writeReviewPatch(patch));

const draftPath = (id: A.ReviewId) => `/api/reviews/${id}/draft`;

export const draft = (id: A.ReviewId) => call("GET", draftPath(id), A.readDraft);

export const addDraftEntry = (id: A.ReviewId, request: A.DraftRequest) =>
  call("POST", `${draftPath(id)}/entries`, A.readDraftEntry, A.writeDraftRequest(request));

export const discardDraftEntry = (id: A.ReviewId, entry: A.DraftEntryId) =>
  call("DELETE", `${draftPath(id)}/entries/${entry}`, A.readDraft);

export const submit = (id: A.ReviewId, request: A.BatchRequest) =>
  call("POST", `/api/reviews/${id}/batches`, A.readSubmitted, A.writeBatchRequest(request));

const viewedPath = (id: A.ReviewId, path?: string) =>
  `/api/reviews/${id}/viewed${path === undefined ? "" : `/${path.split("/").map(encodeURIComponent).join("/")}`}`;

export const viewed = (id: A.ReviewId) => call("GET", viewedPath(id), A.readViewedFiles);

export const markViewed = (id: A.ReviewId, path: string, request: A.ViewedRequest) =>
  call("PUT", viewedPath(id, path), A.readViewedFiles, A.writeViewedRequest(request));

export const unmarkViewed = (id: A.ReviewId, path: string) => call("DELETE", viewedPath(id, path), A.readViewedFiles);
