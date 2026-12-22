(** What a command printed last, to show while it runs. *)

val of_output : string -> string option
(** The last line that isn't blank, as a terminal would leave it: without escape
    codes and other control characters, and what follows a carriage return as a
    line of its own. Bytes that aren't UTF-8 are replaced, and a long line is
    cut short. *)

val of_file : string -> string option
(** {!of_output} of a file's end; [None] too if there is no such file. *)
