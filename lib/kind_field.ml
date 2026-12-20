(* JSON for variants with a payload as one object tagged by a "kind" field:
   {"kind": "revision", ...payload's fields}. *)

include Atdgen_runtime.Json_adapter.Type_field.Make (struct
  let type_field_name = "kind"
end)
