(** Runs functions at the same time and names each result, for any number of
    them and of different types:

    {[
    let open Concurrently in
    let+ commit = fun () -> read_commit head
    and+ files = fun () -> list_files head in
    { commit; files }
    ]}

    If one fails, its error is raised, but perhaps only once others have
    finished: those before it are cancelled, and those after it are not. *)

val ( let+ ) : (unit -> 'a) -> ('a -> 'b) -> 'b
val ( and+ ) : (unit -> 'a) -> (unit -> 'b) -> unit -> 'a * 'b
