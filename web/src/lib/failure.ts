/** Whose fault an error answer is: a 5xx is the server's and may pass, a 4xx is the request's and won't change. */
export type Fault = "server" | "client";

/** An error the server answered with: its status, stable code and message. */
export class ApiError extends Error {
  readonly status: number;
  readonly code: string;
  readonly fault: Fault;
  constructor(status: number, code: string, message: string) {
    super(message);
    this.status = status;
    this.code = code;
    this.fault = status >= 500 ? "server" : "client";
  }
}

/** A request that got no answer: the network failed or nothing was listening. */
export class NoAnswer extends Error {
  constructor(cause: unknown) {
    super("The server didn't answer.", { cause });
  }
}

/** What a failure says to people. */
export const message = (e: unknown) => (e instanceof Error ? e.message : String(e));

async function failure(response: Response): Promise<ApiError> {
  const e = (await response.json()) as { error: string; message: string };
  return new ApiError(response.status, e.error, e.message);
}

/** Fetches `url`, failing with `NoAnswer` when there's no answer and `ApiError` when the answer is an error. */
export async function send(url: string, init?: RequestInit): Promise<Response> {
  let response: Response;
  try {
    response = await fetch(url, init);
  } catch (e) {
    throw new NoAnswer(e);
  }
  if (!response.ok) throw await failure(response);
  return response;
}
