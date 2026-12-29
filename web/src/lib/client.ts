import * as A from "../api.ts";
import { send } from "./failure.ts";
import { encodePath } from "./links.ts";

type Method = "GET" | "POST" | "PUT" | "PATCH" | "DELETE";

async function call<T>(
  method: Method,
  path: string,
  read: (json: unknown) => T,
  body?: unknown,
): Promise<T> {
  const response = await send(path, {
    method,
    headers: body === undefined ? {} : { "content-type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  return read(await response.json());
}

const list =
  <T>(read: (x: unknown) => T) =>
  (json: unknown): T[] =>
    (json as unknown[]).map(read);

export const me = () => call("GET", "/api/me", A.readAuthor);

export const repository = () => call("GET", "/api/repository", A.readRepository);

export const authors = () => call("GET", "/api/authors", list(A.readAuthor));

export const reviews = (state?: A.ReviewStateKind) =>
  call(
    "GET",
    state ? `/api/reviews?state=${A.writeReviewStateKind(state)}` : "/api/reviews",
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
  call("GET", `/api/branches/${encodePath(name)}`, A.readBranchDetail);

export const commit = (oid: A.Oid) => call("GET", `/api/commits/${oid}`, A.readCommit);

/** A file at a commit. */
export const file = (oid: A.Oid, path: string) =>
  call("GET", `/api/commits/${oid}/files/${encodePath(path)}`, A.readFileVersion);

/** What to ask of the name at a position, as an editor asks a language server. */
export type SymbolQuery = "definition" | "declaration" | "references" | "implementation";

const positionIn = (path: string, { line, character }: A.CodePosition) =>
  new URLSearchParams({ path, line: String(line), character: String(character) });

/** Where the name at a position of a file at a commit is defined, declared, used or implemented. */
export const locate = (oid: A.Oid, query: SymbolQuery, path: string, at: A.CodePosition) =>
  call("GET", `/api/commits/${oid}/${query}?${positionIn(path, at)}`, list(A.readLocation));

/** What the index says the name at a position of a file at a commit is. */
export const hover = (oid: A.Oid, path: string, at: A.CodePosition) =>
  call("GET", `/api/commits/${oid}/hover?${positionIn(path, at)}`, list(A.readSymbolDocs));

/** The names that have an answer in a file at a commit, and their symbols. */
export const names = (oid: A.Oid, path: string) =>
  call("GET", `/api/commits/${oid}/names/${encodePath(path)}`, A.readFileNames);

/** Whether a commit has an index to look names up in. */
export const indexState = (oid: A.Oid) => call("GET", `/api/commits/${oid}/index`, A.readIndexState);

/** As indexState, and asks for a commit being viewed to be indexed next. */
export const viewIndex = (oid: A.Oid) => call("POST", `/api/commits/${oid}/index`, A.readIndexState);

/** As viewIndex, and has a commit that couldn't be indexed tried again. */
export const retryIndex = (oid: A.Oid) => call("POST", `/api/commits/${oid}/index/retry`, A.readIndexState);

/** What the index command printed when it last ran on a commit, then what it prints until it ends, as it comes. */
export async function* indexLog(oid: A.Oid, signal: AbortSignal): AsyncGenerator<string> {
  const response = await send(`/api/commits/${oid}/index/log`, { signal });
  const reader = response.body!.pipeThrough(new TextDecoderStream()).getReader();
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return;
    yield value;
  }
}

export const diff = (from: A.Oid, to: A.Oid) =>
  call("GET", `/api/diff?${range(from, to)}`, A.readDiff);

/** The paths of a diff's files, each after those it uses, once the commit it is to is indexed. */
export const diffOrder = (from: A.Oid, to: A.Oid) =>
  call("GET", `/api/diff/order?${range(from, to)}`, list((path) => path as string));

/** A file's contents, read as UTF-8. */
export async function blob(b: A.BlobId): Promise<string> {
  const response = await send(`/api/blobs/${b}`);
  return response.text();
}

/** A file's contents as they are, for the browser to read. */
export async function blobBytes(b: A.BlobId): Promise<Blob> {
  const response = await send(`/api/blobs/${b}`);
  return response.blob();
}

export const keymap = () => call("GET", "/api/keymap", A.readKeymap);

export const themes = () => call("GET", "/api/themes", A.readThemes);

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

export const editDraftEntry = (id: A.ReviewId, entry: A.DraftEntryId, patch: A.DraftEntryPatch) =>
  call("PATCH", `${draftPath(id)}/entries/${entry}`, A.readDraftEntry, A.writeDraftEntryPatch(patch));

export const discardDraftEntry = (id: A.ReviewId, entry: A.DraftEntryId) =>
  call("DELETE", `${draftPath(id)}/entries/${entry}`, A.readDraft);

export const submit = (id: A.ReviewId, request: A.BatchRequest) =>
  call("POST", `/api/reviews/${id}/batches`, A.readSubmitted, A.writeBatchRequest(request));

const viewedPath = (id: A.ReviewId, path?: string) =>
  `/api/reviews/${id}/viewed${path === undefined ? "" : `/${encodePath(path)}`}`;

export const viewed = (id: A.ReviewId) => call("GET", viewedPath(id), A.readViewedFiles);

export const markViewed = (id: A.ReviewId, path: string, blobs: A.FileBlobs) =>
  call("PUT", viewedPath(id, path), A.readViewedFiles, A.writeFileBlobs(blobs));

export const unmarkViewed = (id: A.ReviewId, path: string) => call("DELETE", viewedPath(id, path), A.readViewedFiles);
