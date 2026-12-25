(** GitHub, through its [gh] command. *)

include Provider.S

val details_of_json : Yojson.Safe.t -> Provider.details
(** What [gh pr view] prints. *)
