open Model
open Types

type place = Above | Touches | Below

(* Where a hunk is relative to the lines, which git counts from 1 too. *)
let place (h : Hunk_span.t) (r : Line_range.t) =
  let first = Line.to_one_based r.first in
  let last = Line.to_one_based r.last in
  if h.old_count = 0 then
    (* An insertion after line [old_start]. *)
    if h.old_start < first then Above
    else if h.old_start < last then Touches
    else Below
  else
    let hunk_last = h.old_start + h.old_count - 1 in
    if hunk_last < first then Above
    else if h.old_start > last then Below
    else Touches

let follow hunks (r : Line_range.t) =
  let rec go shift = function
    | [] ->
        Some
          ({ first = Line.shift r.first shift; last = Line.shift r.last shift }
            : Line_range.t)
    | (h : Hunk_span.t) :: rest -> (
        match place h r with
        | Above -> go (shift + h.new_count - h.old_count) rest
        | Touches -> None
        | Below -> go shift [])
  in
  go 0 hunks
