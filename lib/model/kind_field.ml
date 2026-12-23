(* How [api.atd] writes a variant whose payloads are all records: the payload's
   object, with the variant's name in a [kind] field. *)

include Atdgen_runtime.Json_adapter.Type_field.Make (struct
  let type_field_name = "kind"
end)
