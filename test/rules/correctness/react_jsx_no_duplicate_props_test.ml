open Rescript_linter
open React_dom_rules_test_support

let rule = "jsx-no-duplicate-props"

let repeated_names =
  let prefix = "let view = <Card key=\"a\" title ?" in
  let source = source (prefix ^ "key title=?text key=\"c\" />") in
  match Parser.parse source with
  | Error error -> Error (Lint_error.render error)
  | Ok tree ->
      let describe (d : Diagnostic.t) =
        let start = d.range.start.byte_offset - String.length prefix in
        let finish = d.range.finish.byte_offset - String.length prefix in
        (start, finish, d.message, d.fixes)
      in
      let actual =
        React_dom_rules.check ~source tree
        |> List.filter (fun (d : Diagnostic.t) -> d.rule = "react/" ^ rule)
        |> List.map describe
      in
      if
        actual
        = [
            (0, 3, "JSX prop 'key' is specified more than once.", []);
            (4, 9, "JSX prop 'title' is specified more than once.", []);
            (16, 19, "JSX prop 'key' is specified more than once.", []);
          ]
      then Ok ()
      else Error "Expected one diagnostic per repeated name, without fixes"

(* Check before Linter.filter_enabled can hide unwanted work in the DOM pass. *)
let dispatched_rules ~enabled expected =
  let ( let* ) = Result.bind in
  let source = source "let view = <Panel children id id />" in
  let* document =
    Parser.parse_document source |> Result.map_error Lint_error.render
  in
  let config =
    Rule_config.with_options
      { Project_options.default with jsx_runtime = Some React_dom }
      Rule_config.default
  in
  let* config =
    Rule_config.set config ~id:"react/no-children-prop" ~enabled:true
  in
  let* config = Rule_config.set config ~id:("react/" ^ rule) ~enabled in
  let* findings =
    Rule_checks.check ~config ~context:Semantic_model.default_context
      ~project:None ~source document
    |> Result.map_error Lint_error.render
  in
  let actual = List.map (fun (d : Diagnostic.t) -> d.rule) findings in
  if actual = expected then Ok ()
  else Error ("Unexpected raw findings: " ^ String.concat ", " actual)

let checks =
  [
    ( "disabled alongside another DOM rule",
      dispatched_rules ~enabled:false [ "react/no-children-prop" ] );
    ( "enabled alongside another DOM rule",
      dispatched_rules ~enabled:true
        [ "react/no-children-prop"; "react/" ^ rule ] );
    ("silently ignored key", yes rule "<li key=\"fixed\" key />");
    ("shorthand key first", yes rule "<li key key=\"fixed\" />");
    ("ordinary DOM props", yes rule "<button disabled=true disabled=false />");
    ("paired component", yes rule "<Preview caption caption=\"new\"></Preview>");
    ("optional then shorthand", yes rule "<Card ?title title />");
    ("optional value then explicit", yes rule "<Card title=?text title=\"x\" />");
    ("hyphenated names", yes rule "<div data-id=\"a\" data-id=\"b\" />");
    ("spread does not erase names", yes rule "<Card id {...props} id />");
    ("spread alone is not evidence", no rule "<Card {...props} id />");
    ("separate elements", no rule "<Card id><Row id /><Row id /></Card>");
    ( "nested duplicates stay independent",
      check rule 2 "let view = <Card id id><Row id id /></Card>" );
    ("no inferred children prop", no rule "<Panel children> child </Panel>");
    ("distinct names", no rule "<Card title titleText ?subtitle />");
    ("one key", no rule "<li key />");
    ("no props", no rule "<div />");
    ("repeated names in source order", repeated_names);
  ]

let () = Rule_test_runner.run checks
