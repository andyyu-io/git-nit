open Model
open Types

let publish cx rid ~body =
  let review = Stored_review.refresh cx rid in
  Rules.require_live review;
  Rules.require_may_write review (Context.actor cx);
  let comment =
    match review.pull_request with
    | Some pull_request -> Forge_publishing.comment cx review pull_request ~body
    | None -> Some (Local.comment cx review ~body)
  in
  Log.info (fun m ->
      m "commented on the review"
        (Context.done_to rid cx
           (comment
           |> Option.map (fun (c : review_comment) -> Log.review_comment c.n)
           |> Option.to_list)));
  ({ comment } : commented)
