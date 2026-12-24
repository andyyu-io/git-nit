open Model
open Types

type followed = Unchanged of Line_range.t | Modified of Line_range.t | Deleted
type place = Above | Around | Below

let old_last (h : Hunk_span.t) = h.old_start + h.old_count - 1
let new_last (h : Hunk_span.t) = h.new_start + h.new_count - 1

(* Where a hunk is relative to a line. One that only adds lines adds them after
   line [old_start]. *)
let place line (h : Hunk_span.t) =
  if h.old_count = 0 then if h.old_start < line then Above else Below
  else if old_last h < line then Above
  else if h.old_start > line then Below
  else Around

let touches ~first ~last h =
  match (place first h, place last h) with
  | Above, Above | Below, Below -> false
  | (Above | Around | Below), (Above | Around | Below) -> true

(* Where a line is on the new side, asking [within] when a hunk changes it. *)
let follow_line ~within hunks line =
  let rec go shift = function
    | [] -> line + shift
    | (h : Hunk_span.t) :: rest -> (
        match place line h with
        | Above -> go (shift + h.new_count - h.old_count) rest
        | Around -> within h line
        | Below -> line + shift)
  in
  go 0 hunks

let same_offset (h : Hunk_span.t) line =
  min (h.new_start + line - h.old_start) (new_last h)

(* A hunk that only removes lines has them after line [new_start], so the lines
   left start after it and end at it. *)
let first_within (h : Hunk_span.t) line =
  if h.new_count = 0 then h.new_start + 1 else same_offset h line

let last_within (h : Hunk_span.t) line =
  if h.new_count = 0 then h.new_start
  else if line = old_last h then new_last h
  else same_offset h line

let follow hunks (r : Line_range.t) =
  let old_first = Line.to_one_based r.first in
  let old_last = Line.to_one_based r.last in
  let first = follow_line ~within:first_within hunks old_first in
  let last = follow_line ~within:last_within hunks old_last in
  if first > last then Deleted
  else
    let range : Line_range.t =
      {
        first = Line.shift r.first (first - old_first);
        last = Line.shift r.last (last - old_last);
      }
    in
    if List.exists (touches ~first:old_first ~last:old_last) hunks then
      Modified range
    else Unchanged range
