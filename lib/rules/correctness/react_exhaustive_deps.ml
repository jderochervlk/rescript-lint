let metadata =
  Rule_metadata.
    {
      id = "react/exhaustive-deps";
      category = Correctness;
      enabled_by_default = false;
    }

open React_semantic_support

let rec access expression =
  match (Semantic_model.unwrap expression).Parsetree.pexp_desc with
  | Pexp_ident ({ txt = Lident name; _ } as identifier) ->
      Some (identifier, name, [], [])
  | Pexp_field (parent, field) ->
      Option.map
        (fun (identifier, name, fields, children) ->
          let member = Longident.last field.txt in
          ( identifier,
            name ^ "." ^ member,
            fields @ [ member ],
            parent :: children ))
        (access parent)
  | _ -> None

let access_key identity fields = String.concat "." (identity :: fields)

let dependency_name scope expression =
  Option.bind (access expression) (fun (identifier, _, fields, _) ->
      Option.map
        (fun value -> access_key value.Semantic_model.identity fields)
        (Semantic_model.resolve scope identifier.txt))

let dependencies scope expression =
  match (Semantic_model.unwrap expression).Parsetree.pexp_desc with
  | Pexp_array values | Pexp_tuple values ->
      Some (List.filter_map (dependency_name scope) values |> Names.of_list)
  | _ -> None

(* Resolve initializers in their declaration scopes, not at the hook call:
   later shadowing must not change an alias's provenance. *)
let rec stable_alias ~scope_at ~global seen (value : Semantic_model.value) =
  Names.mem value.identity global
  || (not (Names.mem value.identity seen))
     && stable_function value
     &&
     match value.expression with
     | Some expression -> (
         match (Semantic_model.unwrap expression).pexp_desc with
         | Pexp_ident identifier ->
             Option.fold ~none:false
               ~some:
                 (stable_alias ~scope_at ~global
                    (Names.add value.identity seen))
               (Semantic_model.resolve (scope_at expression) identifier.txt)
         | _ -> false)
     | None -> false

let captured ~scope_at ~scope ~global (callback_scope, callback) =
  let references = ref [] in
  let consumed = ref [] in
  let capture inner identifier name fields =
    match Semantic_model.resolve inner identifier with
    | Some value when not (stable_alias ~scope_at ~global Names.empty value)
      -> (
        match Semantic_model.resolve scope identifier with
        | Some outer when outer.identity = value.identity ->
            references :=
              (name, access_key value.identity fields) :: !references
        | _ -> ())
    | _ -> ()
  in
  (* Shorthand props have no expression for the semantic walk to visit. *)
  let capture_prop inner (prop : Jsx_model.property) =
    match prop.value with
    | None -> capture inner (Longident.Lident prop.name) prop.name []
    | Some _ -> ()
  in
  let expression inner expression =
    match expression.Parsetree.pexp_desc with
    | Pexp_jsx_element _ ->
        Option.iter
          (fun element ->
            List.iter (capture_prop inner) element.Jsx_model.props)
          (Jsx_model.of_expression expression)
    | _ when List.exists (fun child -> child == expression) !consumed -> ()
    | _ -> (
        match access expression with
        | Some (identifier, name, fields, children) ->
            consumed := children @ !consumed;
            capture inner identifier.txt name fields
        | None -> ())
  in
  let callbacks = { Semantic_walk.nothing with expression } in
  Semantic_walk.iter callbacks callback_scope
    (Parser.Implementation [ Ast_helper.Str.eval callback ]);
  List.sort_uniq compare !references

let covered dependencies identity =
  Names.exists
    (fun dependency ->
      identity = dependency
      || String.starts_with ~prefix:(dependency ^ ".") identity)
    dependencies

(* A named callback closes over its declaration scope. Only the dependency
   list and the visibility of captured bindings depend on the hook scope. *)
let rec callback_body ~scope_at scope seen expression =
  match (Semantic_model.unwrap expression).Parsetree.pexp_desc with
  | Pexp_ident identifier -> (
      match Semantic_model.resolve scope identifier.txt with
      | Some { expression = Some body; identity; _ }
        when not (Names.mem identity seen) ->
          callback_body ~scope_at (scope_at body) (Names.add identity seen) body
      | _ -> (scope, expression))
  | _ -> (scope, expression)

(* An unresolved open may hide the built-in adapter. Only recover direct
   React calls, never an alias or a replacement module of the same name. *)
let obscured_react_member (scope : Semantic_model.scope) name =
  match Semantic_model.Names.find_opt "React" scope.obscured_modules with
  | Some ({ origin = Some [ "React" ]; _ } as react)
    when not (Semantic_model.Names.mem "React" scope.modules) ->
      Option.bind (Semantic_model.resolve react (Lident name)) (fun value ->
          let expected = react_value [ "React"; name ] in
          if value.identity = expected.identity then value.canonical else None)
  | _ -> None

let hook_path scope funct =
  match canonical scope funct with
  | Some _ as resolved -> resolved
  | None -> (
      match (Semantic_model.unwrap funct).pexp_desc with
      | Pexp_ident { txt = Ldot (Lident "React", name); _ } ->
          obscured_react_member scope name
      | _ -> None)

let inspect_dependencies ~source emit ~scope_at ~global scope expression =
  match expression.Parsetree.pexp_desc with
  | Pexp_apply
      { funct; args = (Nolabel, callback) :: arguments; partial = false; _ }
    -> (
      match hook_path scope funct with
      | Some [ "React"; name ] when List.mem name hooks ->
          let deps =
            match arguments with
            | [ (Nolabel, values) ] -> dependencies scope values
            | [] when String.ends_with ~suffix:"0" name -> Some Names.empty
            | _ -> None
          in
          Option.iter
            (fun dependencies ->
              let callback =
                callback_body ~scope_at scope Names.empty callback
              in
              let missing =
                captured ~scope_at ~scope ~global callback
                |> List.filter (fun (_, identity) ->
                    not (covered dependencies identity))
              in
              if missing <> [] then
                emit
                  (Jsx_model.emit ~source "react/exhaustive-deps"
                     ("Include captured reactive values in the dependency \
                       list: "
                     ^ String.concat ", " (List.map fst missing)
                     ^ ".")
                     expression.pexp_loc))
            deps
      | _ -> ())
  | _ -> ()

let stable_hook_values scope tree =
  let stable = ref Names.empty in
  let add pattern =
    let scope =
      Semantic_model.bind_pattern Semantic_model.empty Unknown pattern
    in
    Semantic_model.Names.iter
      (fun _ value -> stable := Names.add value.Semantic_model.identity !stable)
      scope.values
  in
  let callbacks =
    {
      Semantic_walk.nothing with
      bindings =
        (fun scope _ bindings ->
          List.iter
            (fun (binding : Parsetree.value_binding) ->
              match (Semantic_model.unwrap binding.pvb_expr).pexp_desc with
              | Pexp_apply { funct; _ } -> (
                  match (hook_path scope funct, binding.pvb_pat.ppat_desc) with
                  | ( Some [ "React"; ("useState" | "useReducer") ],
                      Ppat_tuple [ _; setter ] ) ->
                      add setter
                  | Some [ "React"; "useRef" ], Ppat_var _ ->
                      add binding.pvb_pat
                  | _ -> ())
              | _ -> ())
            bindings);
    }
  in
  Semantic_walk.iter callbacks scope tree;
  !stable
