(** Which of a review's events to watch for, written like a Kubernetes selector:
    [kind in (comment, reopened), author.name!=bot]. An event passes if it meets
    every requirement. The keys are fields of the event's JSON. *)

open Model
open Types

type t

type problem =
  | Unknown_key of string
  | Unknown_kind of string
  | No_operator of string  (** What was written for the requirement. *)
  | No_value of string  (** The key it is missing after. *)
  | Unclosed_list of string  (** The key whose list it is. *)
  | Empty_requirement  (** Nothing before or after a comma. *)
  | Unexpected_character of char * string
      (** A character that a value can't have, and the value. *)

val everything : t
val parse : string -> (t, problem) result
val passes : t -> watch_event -> bool
val pp : Format.formatter -> t -> unit
val pp_problem : Format.formatter -> problem -> unit
