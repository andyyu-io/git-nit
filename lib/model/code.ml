(* Marks what is code in text for people, such as a command, a path or a value,
   with backticks. The web page draws it as code (web/src/lib/message.ts). *)

let pp pp_code ppf code = Format.fprintf ppf "`%a`" pp_code code
let string = pp Format.pp_print_string
let path = pp Fs.Path.pp
