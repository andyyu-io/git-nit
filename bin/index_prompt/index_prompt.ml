open Model
open Types

let answer_of_string s : Index_answer.t option =
  match String.lowercase_ascii (String.trim s) with
  | "y" | "yes" -> Some Approve
  | "n" | "no" -> Some Refuse
  | _ -> None

let rec read_answer input ppf =
  Format.fprintf ppf "Approve? [y/n] %!";
  match In_channel.input_line input with
  | None -> None
  | Some line -> (
      match answer_of_string line with
      | Some answer -> Some answer
      | None -> read_answer input ppf)

let ask input ppf command =
  Format.fprintf ppf
    {|This repository wants to run a command to enable go to definition:

    %a

It will run in your worktrees when a branch under review changes.
|}
    Index_command.pp command;
  read_answer input ppf
