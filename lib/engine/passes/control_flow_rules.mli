val check :
  ?enabled:(string -> bool) -> source:Source.t -> Parser.t -> Diagnostic.t list
(** Select inspectors once per file before traversal. Direct callers run all
    control-flow checks unless they supply [enabled]. *)
