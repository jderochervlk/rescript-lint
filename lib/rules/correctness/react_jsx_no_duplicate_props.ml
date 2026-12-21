let metadata =
  Rule_metadata.
    {
      id = "react/jsx-no-duplicate-props";
      category = Correctness;
      enabled_by_default = false;
    }

open React_dom_support

let inspect ~source (element : M.element) =
  let rec scan seen findings = function
    | [] -> List.rev findings
    | (prop : M.property) :: rest ->
        if Names.mem prop.name seen then
          let message =
            Printf.sprintf "JSX prop '%s' is specified more than once."
              prop.name
          in
          let finding = M.emit ~source metadata.id message prop.location in
          scan seen (finding :: findings) rest
        else scan (Names.add prop.name seen) findings rest
  in
  scan Names.empty [] element.props
