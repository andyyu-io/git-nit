import type * as A from "../api";

/** Whether the list of branches offers to request a review of one: it has no
    live review, and has commits of its own as far as we know. One whose base
    doesn't exist may, as the form asks for another base. */
export const requestable = (b: A.Branch): boolean =>
  b.review === undefined && (b.compared === undefined || b.compared.ahead > 0);
