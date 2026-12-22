open Model
open Types

type place = Above | Touches | Below

(* Where a hunk is relative to the lines. *)
let place (h : Hunk_span.t) (r : Line_range.t) =
  if h.old_count = 0 then
    (* An insertion after line [old_start]. *)
    if h.old_start < r.first then Above
    else if h.old_start < r.last then Touches
    else Below
  else
    let last = h.old_start + h.old_count - 1 in
    if last < r.first then Above
    else if h.old_start > r.last then Below
    else Touches

let follow hunks (r : Line_range.t) =
  let rec go shift = function
    | [] ->
        Some ({ first = r.first + shift; last = r.last + shift } : Line_range.t)
    | (h : Hunk_span.t) :: rest -> (
        match place h r with
        | Above -> go (shift + h.new_count - h.old_count) rest
        | Touches -> None
        | Below -> go shift [])
  in
  go 0 hunks
