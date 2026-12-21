module Findings = Set.Make (struct
  type t = string * int * int

  let compare = compare
end)

let deduplicate diagnostics =
  let add (seen, kept) (d : Diagnostic.t) =
    let key = (d.rule, d.range.start.byte_offset, d.range.finish.byte_offset) in
    if Findings.mem key seen then (seen, kept)
    else (Findings.add key seen, d :: kept)
  in
  List.fold_left add (Findings.empty, []) diagnostics |> snd |> List.rev

let select enabled ~source diagnostics rules =
  List.filter_map
    (fun (metadata, inspect) ->
      if enabled metadata.Rule_metadata.id then
        Some (inspect ~source diagnostics)
      else None)
    rules

let check ?(enabled = fun _ -> true) ~source tree =
  let diagnostics = ref [] in
  let expressions =
    select enabled ~source diagnostics
      [
        ( No_constant_binary_expression.metadata,
          No_constant_binary_expression.inspect );
        (No_constant_condition.metadata, No_constant_condition.inspect);
      ]
  in
  let branches =
    select enabled ~source diagnostics
      [
        (No_duplicate_condition.metadata, No_duplicate_condition.inspect);
        (No_identical_branches.metadata, No_identical_branches.inspect);
      ]
  in
  let run checks node = List.iter (fun inspect -> inspect node) checks in
  let inspect_branches =
    match branches with [] -> None | _ -> Some (run branches)
  in
  if expressions <> [] || branches <> [] then
    Control_flow_support.iter ~inspect:(run expressions) ~inspect_branches tree;
  !diagnostics |> List.rev |> Source_range.sort |> deduplicate
