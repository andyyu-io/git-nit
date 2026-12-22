let max_characters = 200
let tail_bytes = 8192

(* Where the escape code whose ESC is before [i] ends. *)
let after_escape line i =
  let length = String.length line in
  let rec skip_while accepts i =
    if i < length && accepts line.[i] then skip_while accepts (i + 1) else i
  in
  let rec after_string i =
    if i >= length then length
    else
      match line.[i] with
      | '\007' -> i + 1
      | '\027' -> i + 2
      | _ -> after_string (i + 1)
  in
  if i >= length then length
  else
    match line.[i] with
    | '[' -> skip_while (fun c -> c >= ' ' && c <= '?') (i + 1) + 1
    | ']' | 'P' | 'X' | '^' | '_' -> after_string (i + 1)
    | _ -> skip_while (fun c -> c >= ' ' && c <= '/') i + 1

let is_control c = c < 0x20 || (c >= 0x7f && c <= 0x9f)

let printable line =
  let text = Buffer.create (String.length line) in
  let rec go characters i =
    if i < String.length line then
      if line.[i] = '\027' then go characters (after_escape line (i + 1))
      else
        let decoded = String.get_utf_8_uchar line i in
        let character = Uchar.utf_decode_uchar decoded in
        let next = i + Uchar.utf_decode_length decoded in
        if line.[i] = '\t' then add characters (Uchar.of_char ' ') next
        else if is_control (Uchar.to_int character) then go characters next
        else add characters character next
  and add characters character next =
    if characters = max_characters then Buffer.add_string text "…"
    else begin
      Buffer.add_utf_8_uchar text character;
      go (characters + 1) next
    end
  in
  go 0 0;
  String.trim (Buffer.contents text)

let of_output output =
  String.map (function '\r' -> '\n' | c -> c) output
  |> String.split_on_char '\n' |> List.rev
  |> List.find_map (fun line ->
      match printable line with "" -> None | shown -> Some shown)

let tail channel =
  let length = In_channel.length channel in
  let from = Int64.max 0L (Int64.sub length (Int64.of_int tail_bytes)) in
  In_channel.seek channel from;
  In_channel.input_all channel

let of_file path =
  if Sys.file_exists path then of_output (In_channel.with_open_bin path tail)
  else None
