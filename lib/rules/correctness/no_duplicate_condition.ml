let metadata =
  Rule_metadata.
    {
      id = "no-duplicate-condition";
      category = Correctness;
      enabled_by_default = true;
    }

open Control_flow_support

module Tests = Set.Make (struct
  type t = Parsetree.pattern option * Parsetree.expression

  let compare = compare
end)

(* An unstable test breaks the sequence for every pattern, not just its own. *)
let remember report seen pattern condition =
  if not (stable condition) then Tests.empty
  else
    let key = (Option.map normalized_pattern pattern, normalized condition) in
    if Tests.mem key seen then (
      report condition;
      seen)
    else Tests.add key seen

let inspect ~source diagnostics branches =
  let report =
    emit ~source diagnostics metadata.id
      "This condition duplicates an earlier condition in the same chain."
  in
  let inspect_case seen (case : Parsetree.case) =
    match case.pc_guard with
    | None -> Tests.empty
    | Some guard -> remember report seen (Some case.pc_lhs) guard
  in
  let inspect_if seen (condition, _) = remember report seen None condition in
  let (_ : Tests.t) =
    match branches with
    | If_chain (branches, _) -> List.fold_left inspect_if Tests.empty branches
    | Switch cases -> List.fold_left inspect_case Tests.empty cases
  in
  ()
