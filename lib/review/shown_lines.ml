open Model
open Types

(* The first and last line of a hunk on a side. One with none there is between
   its start and the next line, so it ends before it starts. *)
let span (side : Side.t) (h : Hunk_span.t) =
  let start, count =
    match side with
    | `Old -> (h.old_start, h.old_count)
    | `New -> (h.new_start, h.new_count)
  in
  if count = 0 then (start + 1, start) else (start, start + count - 1)

(* Hunks whose context meets are shown as one. *)
let join shown (first, last) =
  match shown with
  | (joined_first, joined_last) :: rest when first <= joined_last + 1 ->
      (joined_first, last) :: rest
  | _ -> (first, last) :: shown

let has ~context hunks side (r : Line_range.t) =
  hunks
  |> List.map (fun h ->
      let first, last = span side h in
      (first - context, last + context))
  |> List.fold ~init:[] join
  |> List.exists @@ fun (first, last) ->
     first <= Line.to_one_based r.first && Line.to_one_based r.last <= last
