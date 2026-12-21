val rule_ids : string list

val check :
  ?module_signatures:(string * Parsetree.signature) list ->
  ?check_duplicate_props:bool ->
  source:Source.t ->
  Parser.t ->
  Diagnostic.t list
(** Direct callers get the full DOM pass by default. Set [check_duplicate_props]
    to [false] to skip the prop scan and its diagnostics entirely. *)
