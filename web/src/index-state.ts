import type * as A from "./api";

/** When a state may change: never, or by itself, or only when someone does
    something outside the page, such as restarting serve. */
export type Settled = "for good" | "until something is done" | "not yet";

export function settled(state: A.IndexState): Settled {
  switch (state.kind) {
    case "Indexed":
      return "for good";
    case "Failed":
    case "Not_followed":
    case "No_command":
      return "until something is done";
    case "Indexing":
    case "Queued":
    case "Uncommitted_changes":
    case "Not_allowed":
    case "Denied":
    case "Unreadable":
    case "Not_checked_out":
      return "not yet";
  }
}

/** How a state looks: ready, being made, waiting, needing someone, or off. */
export type Look = "ready" | "busy" | "waiting" | "warning" | "error" | "off";

/** What a state is about, such as which command or where. */
export type Fact = { name: string; value: string };

/** What the page says of a state: in a word or two, then in a sentence that the
    command to run follows, if there is one. */
export type Words = { look: Look; name: string; sentence: string; run?: string; facts: Fact[] };

const checkoutFacts = ({ command, worktree }: A.IndexCheckout): Fact[] => [
  { name: "Command", value: command },
  { name: "Worktree", value: worktree },
];

/** Undefined when the project doesn't say how to index it, which needs no words. */
export function words(state: A.IndexState): Words | undefined {
  switch (state.kind) {
    case "Indexed":
      return {
        look: "ready",
        name: "ready",
        sentence: "Click a name to see where it is defined and used.",
        facts: [],
      };
    case "Indexing":
      return {
        look: "busy",
        name: "indexing",
        sentence: "Indexing this commit. Names can be clicked when it is done.",
        facts: checkoutFacts(state.value),
      };
    case "Queued":
      return {
        look: "waiting",
        name: "waiting",
        sentence: "This commit is waiting its turn to be indexed.",
        facts: [],
      };
    case "Uncommitted_changes":
      return {
        look: "waiting",
        name: "waiting for uncommitted changes",
        sentence: "This commit is indexed once the worktree's changes are committed or stashed.",
        facts: [{ name: "Worktree", value: state.value.worktree }],
      };
    case "Not_allowed":
      return {
        look: "warning",
        name: "not allowed yet",
        sentence: "Names can't be clicked until you allow the command that indexes them. In the worktree, run:",
        run: "git nit allow",
        facts: checkoutFacts(state.value),
      };
    case "Denied":
      return {
        look: "off",
        name: "denied",
        sentence: "The command that indexes this project was denied. To allow it, run this in the worktree:",
        run: "git nit allow",
        facts: checkoutFacts(state.value),
      };
    case "Failed":
      return {
        look: "error",
        name: "failed",
        sentence: "Indexing this commit failed. To try again, commit a fix or restart git nit serve.",
        facts: [
          { name: "Error", value: state.value.problem.message },
          { name: "Output", value: state.value.log_file },
        ],
      };
    case "Unreadable":
      return {
        look: "error",
        name: "unreadable",
        sentence: "Whether to index this commit can't be read from .git-nit and git config.",
        facts: [{ name: "Error", value: state.value.message }],
      };
    case "Not_checked_out":
      return {
        look: "off",
        name: "not checked out",
        sentence: "This commit is indexed once a worktree has its branch checked out.",
        facts: [{ name: "Branch", value: state.value }],
      };
    case "Not_followed":
      return {
        look: "off",
        name: "not indexed",
        sentence: "Only the latest commit of an open review is indexed.",
        facts: [],
      };
    case "No_command":
      return undefined;
  }
}
