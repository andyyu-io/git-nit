open Model
open Types

let mode_of_string = function
  | "000000" -> None
  | "100644" -> Some `Regular
  | "100755" -> Some `Executable
  | "120000" -> Some `Symlink
  | "160000" -> Some `Submodule
  | m -> Format.kasprintf failwith "File_version.parse: unknown file mode %s" m

let parse ~mode ~blob path =
  mode_of_string mode
  |> Option.map @@ fun mode ->
     { path; blob = Blob_id.of_string blob; mode; language = None }
