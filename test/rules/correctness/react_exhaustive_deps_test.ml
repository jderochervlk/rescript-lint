let aliased_module_dag () =
  let open Rescript_linter in
  let value =
    {
      (React_semantic_support.react_value [ "Helpers"; "eq" ]) with
      typ = Semantic_model.Function ([], Bool);
    }
  in
  let leaf = Semantic_model.add_value "eq" value Semantic_model.empty in
  let shared =
    List.fold_left
      (fun nested _ ->
        Semantic_model.empty
        |> Semantic_model.add_module "Left" nested
        |> Semantic_model.add_module "Right" nested)
      leaf (List.init 30 Fun.id)
  in
  let scope = Semantic_model.add_module "Helpers" shared Semantic_model.empty in
  let globals = React_semantic_support.globals scope in
  if
    React_semantic_support.Names.cardinal globals = 1
    && React_semantic_support.Names.mem value.identity globals
  then Ok ()
  else Error "aliased module DAG lost stable function identity"

let missing_dependency ?context ~prefix ~hook ~suffix name =
  let open Rescript_linter in
  let text = prefix ^ hook ^ suffix in
  let source = Source.{ filename = "react.res"; kind = Implementation; text } in
  match Parser.parse source with
  | Error error -> Error (Lint_error.render error)
  | Ok tree -> (
      match React_semantic_rules.check ?context ~source tree with
      | [ finding ]
        when finding.rule = "react/exhaustive-deps"
             && finding.message
                = "Include captured reactive values in the dependency list: "
                  ^ name ^ "."
             && finding.range.start.byte_offset = String.length prefix
             && finding.range.finish.byte_offset
                = String.length prefix + String.length hook ->
          Ok ()
      | _ -> Error ("Expected only " ^ name ^ " at the hook call: " ^ text))

let missing_caption jsx =
  missing_dependency
    ~prefix:
      "module Preview = {@react.component let make = (~caption) => \
       React.string(caption)}\n\
       @react.component let make = (~caption) => "
    ~hook:("React.useMemo0(() => " ^ jsx ^ ")")
    ~suffix:"" "caption"

let open_checks =
  let open React_semantic_rules_test_support in
  let component =
    "@react.component let make = (~renderItem) => React.useMemo1(() => \
     renderItem(), [])"
  in
  let shadow = "module React = {let useMemo1 = (fn, deps) => fn()}\n" in
  let render_item ?context prelude =
    missing_dependency ?context
      ~prefix:
        (prelude
       ^ "\n@react.component\nlet make = (~renderItem) => {\n  let _result = ")
      ~hook:"React.useMemo1(() => renderItem(), [])" ~suffix:"\n  React.null\n}"
      "renderItem"
  in
  [
    ("unresolved open", render_item "open ReactNative\n");
    ("multiple unknown opens", render_item "open Missing\nopen Other");
    ("known empty open", render_item "module Empty = {}\nopen Empty");
    ("no open", render_item "");
    ( "opaque project module",
      render_item
        ~context:
          {
            Rescript_linter.Semantic_model.default_context with
            project_modules = [ "ReactNative" ];
          }
        "open ReactNative" );
    ( "supplied dependency after unknown open",
      deps 0
        "open Missing\n\
         let useItem = renderItem => React.useMemo1(() => renderItem(), \
         [renderItem])" );
    ( "JSX shorthand after unknown open",
      deps 1
        "open Missing\n\
         @react.component let make = (~caption) => React.useMemo0(() => \
         <Preview caption />)" );
    ( "local open before reactive binding",
      deps 1
        "let useItem = () => {open Missing; let id = read()\n\
         React.useMemo0(() => id)}" );
    ( "unknown open does not restore obscured values",
      deps 0 "let useItem = id => {open Missing; React.useMemo0(() => id)}" );
    ( "shadow before unknown open",
      deps 0 (shadow ^ "open Missing\n" ^ component) );
    ( "replacement React re-exporting a hook is not the built-in adapter",
      deps 0
        ("module OriginalReact = React\n\
          module React = {let useMemo1 = OriginalReact.useMemo1}\n\
          open Missing\n" ^ component) );
    ("shadow after unknown open", deps 0 ("open Missing\n" ^ shadow ^ component));
    ( "opening a known React shadow after an unknown open",
      deps 0
        ("module Other = {" ^ shadow ^ "}\nopen Missing\nopen Other\n"
       ^ component) );
    ("unknown include is not an open", deps 0 ("include Missing\n" ^ component));
    ( "unknown include clears earlier open evidence",
      deps 0 ("open Missing\ninclude Other\n" ^ component) );
    ( "unknown open does not recover an alias",
      deps 0
        "module R = React\n\
         open Missing\n\
         let useItem = id => R.useMemo0(() => id)" );
    ( "unknown open does not infer bare hooks",
      deps 0 "open Missing\nlet useItem = id => useMemo0(() => id)" );
    ( "stable hook values after unknown open",
      missing_dependency
        ~prefix:
          "open Missing\n\
           let useItem = id => {\n\
           let (_, set) = React.useState(() => 0)\n\
           let (_, dispatch) = React.useReducer(reduce, 0)\n\
           let input = React.useRef(None)\n"
        ~hook:"React.useEffect0(() => {send(set, dispatch, input, id)\nNone})"
        ~suffix:"}" "id" );
  ]

let checks_react_semantic_rules_test_support =
  let open React_semantic_rules_test_support in
  [
    ( "changing external function alias",
      deps 1
        "@val external currentHandler: unit => unit = \"currentHandler\"\n\
         let useHandler = () => {let handler = currentHandler\n\
         React.useMemo(() => handler(), [])}" );
    ( "changing external function alias chain",
      deps 1
        "@val external currentHandler: unit => unit = \"currentHandler\"\n\
         let useHandler = () => {let handler = currentHandler\n\
         let alias = handler\n\
         React.useMemo(() => alias(), [])}" );
    ( "changing external function in module",
      deps 1
        "module Handlers = {@val external current: unit => unit = \
         \"currentHandler\"}\n\
         let useHandler = () => {let handler = Handlers.current\n\
         React.useMemo(() => handler(), [])}" );
    ( "changing external scalar alias",
      deps 1
        "@val external currentId: int = \"currentId\"\n\
         let useId = () => {let id = currentId\n\
         React.useMemo(() => id, [])}" );
    ( "changing external scalar alias chain",
      deps 1
        "@val external currentId: int = \"currentId\"\n\
         let useId = () => {let id = currentId\n\
         let alias = id\n\
         React.useMemo(() => alias, [])}" );
    ( "external module function alias",
      deps 0
        "module Helpers = {@module(\"./helpers.mjs\") external eq: (int, int) \
         => bool = \"eq\"}\n\
         let useEqual = (~left, ~right) => {let eq = Helpers.eq\n\
         React.useMemo(() => eq(left, right), (left, right))}" );
    ( "external alias chain and declaration shadowing",
      deps 0
        "module Helpers = {@module(\"./helpers.mjs\") external eq: (int, int) \
         => bool = \"eq\"}\n\
         let useEqual = (~left, ~right) => {let eq = Helpers.eq\n\
         let same = eq\n\
         module Helpers = {let eq = (a, b) => a == b}\n\
         let eq = left\n\
         React.useMemo(() => same(left, right), (left, right))}" );
    ( "nested module function higher order alias",
      deps 0
        "module Helpers = {module Nested = {let eq = (a, b) => a == b}}\n\
         let useEqual = (~left, ~right) => {module H = Helpers.Nested\n\
         let eq = H.eq\n\
         React.useMemo(() => Array.map(left, eq), (left, right))}" );
    ( "missing reactive input beside stable alias",
      deps 1
        "module Helpers = {let eq = (a, b) => a == b}\n\
         let useEqual = (~left, ~right) => {let eq = Helpers.eq\n\
         React.useMemo(() => eq(left, right), [left])}" );
    ( "parameter alias remains reactive",
      deps 1
        "let useEqual = (~eq, ~left, ~right) => {let same = eq\n\
         React.useMemo(() => same(left, right), (left, right))}" );
    ( "closure alias remains reactive",
      deps 1
        "let useEqual = (~left, ~right) => {let eq = (a, b) => a == left + b\n\
         let same = eq\n\
         React.useMemo(() => same(left, right), (left, right))}" );
    ( "local module closure remains reactive",
      deps 1
        "let useEqual = (~left, ~right) => {module Helpers = {let eq = (a, b) \
         => a == left + b}\n\
         let same = Helpers.eq\n\
         React.useMemo(() => same(left, right), (left, right))}" );
    ( "module function shadowed by parameter",
      deps 1
        "module Helpers = {let eq = (a, b) => a == b}\n\
         let useEqual = (~eq, ~left, ~right) => {let same = eq\n\
         React.useMemo(() => same(left, right), (left, right))}" );
    ( "record function alias remains reactive",
      deps 1
        "let useEqual = (~helpers, ~left, ~right) => {let eq = helpers.eq\n\
         React.useMemo(() => eq(left, right), (left, right))}" );
    ( "call result remains reactive",
      deps 1
        "module Helpers = {let create = () => (a, b) => a == b}\n\
         let useEqual = (~left, ~right) => {let eq = Helpers.create()\n\
         React.useMemo(() => eq(left, right), (left, right))}" );
    ( "unknown module member remains reactive",
      deps 1
        "let useEqual = (~left, ~right) => {let eq = UnknownHelpers.eq\n\
         React.useMemo(() => eq(left, right), (left, right))}" );
    ( "module callback stable",
      deps 0
        "let loadUser = _ => ()\n\
         let id = 1\n\
         React.useEffect1(() => {loadUser(id)\n\
         None}, [])" );
    ( "custom hook input reactive",
      deps 1
        "let loadUser = _ => ()\n\
         let useUser = id => React.useEffect1(() => {loadUser(id)\n\
         None}, [])" );
    ( "custom hook complete",
      deps 0
        "let loadUser = _ => ()\n\
         let useUser = id => React.useEffect1(() => {loadUser(id)\n\
         None}, [id])" );
    ( "missing param dependency",
      deps 1
        "@react.component let make = (~userId) => {React.useEffect1(() => \
         {loadUser(userId)\n\
         None}, [])\n\
         <div />}" );
    ( "provided param dependency",
      deps 0
        "@react.component let make = (~userId) => {React.useEffect1(() => \
         {loadUser(userId)\n\
         None}, [userId])\n\
         <div />}" );
    ( "field dependency",
      deps 0
        "@react.component let make = (~user) => {React.useEffect1(() => \
         {loadUser(user.id)\n\
         None}, [user.id])\n\
         <div />}" );
    ( "different field dependency",
      deps 1
        "@react.component let make = (~user) => {React.useEffect1(() => \
         {loadUser(user.name)\n\
         None}, [user.id])\n\
         <div />}" );
    ( "object dependency covers fields",
      deps 0
        "@react.component let make = (~user) => {React.useEffect1(() => \
         {loadUser(user.name)\n\
         None}, [user])\n\
         <div />}" );
    ( "callback local shadow",
      deps 0
        "@react.component let make = (~id) => {React.useEffect1(() => {let id \
         = 0\n\
         loadUser(id)\n\
         None}, [])\n\
         <div />}" );
    ( "global value stable",
      deps 0
        "let id = 1\n\
         @react.component let make = () => {React.useEffect1(() => {loadUser(id)\n\
         None}, [])\n\
         <div />}" );
    ( "tuple deps",
      deps 0
        "@react.component let make = (~left, ~right) => {React.useMemo2(() => \
         left + right, (left, right))\n\
         <div />}" );
    ( "zero dependency hook",
      deps 1
        "@react.component let make = (~id) => {React.useEffect0(() => \
         {loadUser(id)\n\
         None})\n\
         <div />}" );
    ( "hook alias",
      deps 1
        "let effect = React.useEffect1\n\
         @react.component let make = (~id) => {effect(() => {loadUser(id)\n\
         None}, [])\n\
         <div />}" );
    ( "module alias",
      deps 1
        "module R = React\n\
         @react.component let make = (~id) => {R.useEffect1(() => {loadUser(id)\n\
         None}, [])\n\
         <div />}" );
    ( "React shadow",
      deps 0
        "module React = {let useEffect1 = (callback, deps) => ()}\n\
         @react.component let make = (~id) => {React.useEffect1(() => \
         {loadUser(id)\n\
         None}, [])\n\
         <div />}" );
    ( "setter stable",
      deps 0
        "@react.component let make = () => {let (_, setCount) = \
         React.useState(() => 0)\n\
         React.useEffect1(() => {setCount(_ => 1)\n\
         None}, [])\n\
         <div />}" );
    ( "state reactive",
      deps 1
        "@react.component let make = () => {let (count, _) = React.useState(() \
         => 0)\n\
         React.useEffect1(() => {loadUser(count)\n\
         None}, [])\n\
         <div />}" );
    ( "callback binding",
      deps 1
        "@react.component let make = (~id) => {let effect = () => {loadUser(id)\n\
         None}\n\
         React.useEffect1(effect, [])\n\
         <div />}" );
    ( "named callback captures module caption, not component prop",
      deps 0
        "let caption = \"fixed\"\n\
         let render = () => <Preview caption />\n\
         @react.component let make = (~caption) => React.useMemo0(render)" );
    ( "explicit prop in named callback precedes local shadow",
      deps 0
        "let caption = \"fixed\"\n\
         @react.component let make = (~title) => {\n\
         let render = () => <Preview caption={caption} />\n\
         let caption = title\n\
         React.useMemo0(render)}" );
    ( "callback alias keeps original reactive target after rebinding",
      deps 1
        "@react.component let make = (~caption) => {\n\
         let render = () => <Preview caption />\n\
         let preview = render\n\
         let render = () => React.null\n\
         React.useMemo0(preview)}" );
    ( "named callback captures reactive shorthand",
      deps 1
        "@react.component let make = (~caption) => {\n\
         let render = () => <Preview caption />\n\
         React.useMemo0(render)}" );
    ( "named callback shorthand dependency is covered",
      deps 0
        "@react.component let make = (~caption) => {\n\
         let render = () => <Preview caption />\n\
         React.useMemo1(render, [caption])}" );
    ( "annotation payload",
      deps 0 "@@example(React.useEffect1(() => {loadUser(id)\nNone}, []))" );
    ("JSX shorthand", missing_caption "<Preview caption />");
    ("explicit JSX value", missing_caption "<Preview caption={caption} />");
    ("optional JSX shorthand", missing_caption "<Preview ?caption />");
    ("paired JSX shorthand", missing_caption "<Preview caption></Preview>");
    ( "repeated JSX capture",
      missing_caption "<><Preview caption /><Preview caption={caption} /></>" );
    ( "JSX shorthand covered by dependency",
      deps 0
        "@react.component let make = (~caption) => React.useMemo1(() => \
         <Preview caption />, [caption])" );
    ( "explicit JSX label is not a capture",
      deps 0
        "@react.component let make = (~caption, ~title) => React.useMemo1(() \
         => <Preview caption={title} />, [title])" );
    ( "module-level JSX shorthand is stable",
      deps 0
        "let caption = \"static\"\n\
         @react.component let make = () => React.useMemo0(() => <Preview \
         caption />)" );
    ( "JSX shorthand local shadow",
      deps 0
        "@react.component let make = (~caption) => React.useMemo0(() => {let \
         caption = \"local\"\n\
         <Preview caption />})" );
  ]

let () =
  Rule_test_runner.run open_checks;
  Rule_test_runner.run checks_react_semantic_rules_test_support;
  Rule_test_runner.run [ ("aliased module DAG", aliased_module_dag ()) ]
