import type * as A from "../api";

/** When a state may change: never, or by itself, or only when someone does
    something, such as retrying. */
export type Settled = "for good" | "until something is done" | "not yet";

export function settled(state: A.IndexState): Settled {
  switch (state.kind) {
    case "Indexed":
      return "for good";
    case "Indexed_with_errors":
    case "Failed":
    case "No_command":
      return "until something is done";
    case "Not_checked_out":
      return state.value.branch === undefined ? "until something is done" : "not yet";
    case "Indexing":
    case "Queued":
    case "Uncommitted_changes":
    case "Not_allowed":
    case "Denied":
    case "Unreadable":
    case "Not_followed":
      return "not yet";
  }
}

/** Whether names can be looked up, though some may be missing. */
export const hasIndex = (state: A.IndexState): boolean =>
  state.kind === "Indexed" || state.kind === "Indexed_with_errors";

/** Whether the command that indexes the commit is running or has failed, so that
    what it printed is of interest. */
export function hasLog(state: A.IndexState): boolean {
  switch (state.kind) {
    case "Indexing":
    case "Failed":
      return true;
    case "Indexed":
    case "Indexed_with_errors":
    case "Queued":
    case "Uncommitted_changes":
    case "Not_allowed":
    case "Denied":
    case "Unreadable":
    case "Not_checked_out":
    case "Not_followed":
    case "No_command":
      return false;
  }
}

/** Whether the command has yet to run on the commit, if it ever will. */
export const isWaiting = (state: A.IndexState): boolean => !hasLog(state) && !hasIndex(state);

/** How a state stands out: not at all, as needing someone, or as broken. */
export type Tone = "plain" | "warning" | "error";

/** What a state is about, such as which command or where: a value that is code
    as it stands, or a message for people. */
export type Fact = { kind: "code" | "message"; name: string; value: string };

/** What the page says of a state: in a few words, always shown, then in a
    sentence that the command to run follows, if there is one. */
export type Words = {
  tone: Tone;
  label: string;
  /** When what the label says began: the time since then follows it. */
  since?: A.Time;
  sentence: string;
  run?: string;
  facts: Fact[];
};

const sourceFacts = ({ command, source }: A.IndexCommandSource): Fact[] => [
  { kind: "code", name: "Command", value: command },
  { kind: "code", name: "Worktree", value: source },
];

const indexingFacts = ({ command, worktree }: A.Indexing): Fact[] => [
  { kind: "code", name: "Command", value: command },
  { kind: "code", name: "Worktree", value: worktree },
];

export function words(state: A.IndexState): Words {
  switch (state.kind) {
    case "Indexed":
      return {
        tone: "plain",
        label: "Indexed",
        sentence: "Click a name to see where it is defined and used.",
        facts: [],
      };
    case "Indexed_with_errors": {
      const { files, files_with_errors, first } = state.value;
      return {
        tone: "warning",
        label: "Indexed with errors",
        sentence: `Some names may not be clickable, as the indexer found errors in ${files_with_errors} of ${files} files. Once they are fixed, run this in the worktree and reload the page:`,
        run: "git nit index run",
        facts: [
          { kind: "code", name: "File", value: first.path },
          { kind: "message", name: "Error", value: first.message },
        ],
      };
    }
    case "Indexing":
      return {
        tone: "plain",
        label: "Indexing…",
        since: state.value.started_at,
        sentence: "Indexing this commit. Names can be clicked when it is done.",
        facts: indexingFacts(state.value),
      };
    case "Queued":
      return {
        tone: "plain",
        label: "Waiting to be indexed",
        sentence: "This commit is waiting its turn to be indexed.",
        facts: [],
      };
    case "Uncommitted_changes":
      return {
        tone: "plain",
        label: "Not indexed: uncommitted changes",
        sentence: "This commit is indexed once the worktree's changes are committed or stashed.",
        facts: [{ kind: "code", name: "Worktree", value: state.value.worktree }],
      };
    case "Not_allowed":
      return {
        tone: "warning",
        label: "Not indexed: run git nit index allow",
        sentence: "Names can't be clicked until you allow the command that indexes them. In the worktree, run:",
        run: "git nit index allow",
        facts: sourceFacts(state.value),
      };
    case "Denied":
      return {
        tone: "plain",
        label: "Not indexed: denied",
        sentence: "The command that indexes this project was denied. To allow it, run this in the worktree:",
        run: "git nit index allow",
        facts: sourceFacts(state.value),
      };
    case "Failed":
      return {
        tone: "error",
        label: "Indexing failed",
        sentence: "Indexing this commit failed. Commit a fix, or retry if the problem was elsewhere.",
        facts: [
          { kind: "message", name: "Error", value: state.value.problem.message },
          { kind: "code", name: "Output", value: state.value.log_file },
        ],
      };
    case "Unreadable":
      return {
        tone: "error",
        label: "Not indexed: can't read .git-nit",
        sentence: "Whether to index this commit can't be read from .git-nit and git config.",
        facts: [{ kind: "message", name: "Error", value: state.value.message }],
      };
    case "Not_checked_out":
      return {
        tone: "plain",
        label: "Not indexed: not checked out",
        sentence: "This commit is indexed once a worktree has it checked out.",
        facts: state.value.branch === undefined ? [] : [{ kind: "code", name: "Branch", value: state.value.branch }],
      };
    case "Not_followed":
      return {
        tone: "plain",
        label: "Not indexed",
        sentence: "This commit is indexed when it is viewed.",
        facts: [],
      };
    case "No_command":
      return {
        tone: "plain",
        label: "Not indexed: no index command",
        sentence: "No command indexes this project. Commit a .git-nit with one or, to set one in git config, run:",
        run: "git nit index setup --apply",
        facts: [],
      };
  }
}
