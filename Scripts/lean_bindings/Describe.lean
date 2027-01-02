import Lean

open Lean Meta Elab Command

private def describeSimpleEnum? (name : Name) : MetaM (Option Json) := do
  let env ← getEnv
  let some (.inductInfo indVal) := env.find? name
    | return none
  if isPrivateName name then
    throwError "private inductive {name} cannot be exported"
  if (getStructureInfo? env name).isSome then
    throwError "structure {name} is not supported as a field type"
  if !indVal.levelParams.isEmpty || indVal.numParams != 0 || indVal.numIndices != 0 ||
      indVal.isRec || indVal.isUnsafe || indVal.ctors.isEmpty then
    throwError "unsupported inductive {name}: only simple non-recursive fieldless enumerations are supported"
  let cases ← indVal.ctors.mapM fun ctor => do
    let some (.ctorInfo ctorVal) := env.find? ctor
      | throwError "missing constructor info for {ctor}"
    if ctorVal.numParams != 0 || ctorVal.numFields != 0 then
      throwError "inductive {name} constructor {ctor} carries payload fields"
    let .str _ caseName := ctor
      | throwError "unsupported constructor name {ctor}"
    return toJson caseName
  return some <| Json.mkObj [
    ("kind", toJson "enum"),
    ("name", toJson name.toString),
    ("cases", Json.arr cases.toArray)
  ]

private partial def describeFieldType (allowSeq : Bool) (allowOption : Bool) (field : Name) (type : Expr) : MetaM Json := do
  match type with
  | .const scalar [] =>
    if [``Bool, ``Nat, ``UInt8, ``UInt16, ``UInt32, ``UInt64].contains scalar then
      return toJson scalar.toString
    if allowSeq && scalar == ``ByteArray then
      return toJson scalar.toString
    if let some enumJson ← describeSimpleEnum? scalar then
      return enumJson
  | .app (.const fn _) arg =>
    if allowOption && fn == ``Option then
      let inner ← describeFieldType false false field arg
      return Json.mkObj [("kind", toJson "option"), ("inner", inner)]
    if allowSeq then
      match arg with
      | .const elem [] =>
        if fn == ``Array && elem == ``UInt64 then
          return toJson "Array UInt64"
        if fn == ``List && elem == ``Nat then
          return toJson "List Nat"
      | _ => pure ()
  | _ => pure ()
  let reduced ← whnfR type
  if reduced != type then
    return ← describeFieldType allowSeq allowOption field reduced
  throwError "unsupported field {field}: {type}"

private def describeRecord (name : Name) : MetaM Json := do
  let some info := getStructureInfo? (← getEnv) name
    | throwError "{name} must be a record"
  let fields ← info.fieldNames.mapM fun field => do
    -- Peel only the projection's record receiver. Further binders belong to
    -- the field itself (e.g. a callback), not to the projection.
    let .forallE _ _ type _ := (← getConstInfo (name ++ field)).type
      | throwError "expected a record projection for {field}"
    let typeJson ← describeFieldType true true field type
    return Json.arr #[toJson field.toString, typeJson]
  if fields.isEmpty then throwError "empty record {name}"
  return Json.mkObj [("name", toJson name.toString), ("fields", Json.arr fields)]

private def describeBorrowedMachineFunction (type : Expr) : MetaM (List String × String) := do
  let mut parameters : List String := []
  let mut result := type
  for _ in [:10] do
    match result with
    | .forallE _ (.const field []) tail .default =>
      unless [``USize, ``UInt8, ``UInt16, ``UInt32, ``UInt64, ``Bool, ``Int].contains field do
        throwError "borrowed scan requires explicit bounded machine-width inputs"
      parameters := parameters ++ [field.toString]
      result := tail
    | .forallE _ (.app (.const array _) (.const value [])) tail .default =>
      unless array == ``Array && value == ``UInt32 do
        throwError "borrowed scan requires an audited array input"
      parameters := parameters ++ ["Array UInt32"]
      result := tail
    | _ => break
  if let .const value [] := result then
    if value == ``USize then return (parameters, value.toString)
  match result with
  | .const value [] =>
    if value == ``ByteArray then return (parameters, "ByteArray")
    if value == `ParserProofs.SourcePositions.Window then
      let some info := getStructureInfo? (← getEnv) value
        | throwError "expected a source window record"
      unless info.fieldNames == #[`line, `start, `stop] do
        throwError "expected line, start and stop projections in source window"
      for field in info.fieldNames do
        let .forallE _ _ (.const type []) _ := (← getConstInfo (value ++ field)).type
          | throwError "expected a scalar source window field"
        unless type == ``Nat do throwError "source window fields must be Nat"
      return (parameters, value.toString)
    unless [``Bool, ``UInt8, ``UInt32, ``UInt64, ``USize].contains value do
      throwError "borrowed scan requires a bounded scalar result"
    return (parameters, value.toString)
  | .app (.const io _) (.const value []) =>
    if io == ``BaseIO && value == ``UInt8 then return (parameters, "BaseIO UInt8")
    if io == ``BaseIO && value == ``UInt64 then return (parameters, "BaseIO UInt64")
    if io == ``IO && value == ``ByteArray then return (parameters, "IO ByteArray")
    unless io == ``IO && [``UInt64, ``UInt32, ``UInt8, ``USize, ``Unit, ``Bool].contains value do
      throwError "borrowed scan requires a bounded IO result"
    return (parameters, "IO " ++ value.toString)
  | .app (.const option _) (.app (.app (.const prod _) (.const first [])) (.app (.const array _) (.const value []))) =>
    unless option == ``Option && prod == ``Prod && first == ``Nat && array == ``Array && value == ``UInt64 do
      throwError "borrowed scan requires an audited optional array result"
    return (parameters, "Option (Nat × Array UInt64)")
  | .app (.const io _) (.app (.const array _) (.app (.app (.const prod _) (.const first [])) (.const second []))) =>
    unless io == ``IO && array == ``Array && prod == ``Prod && first == ``UInt32 && second == ``Bool do
      throwError "borrowed scan requires an audited array product result"
    return (parameters, "IO (Array (UInt32 × Bool))")
  | .app (.const io _) (.app (.const array _) (.const value [])) =>
    if io == ``IO && array == ``Option && value == ``String then
      return (parameters, "IO (Option String)")
    unless io == ``IO && array == ``Array && value == ``UInt32 do
      throwError "borrowed scan requires an audited array result"
    return (parameters, "IO (Array UInt32)")
  | .app (.const io _) (.app (.app (.const prod _) (.const first []))
        (.app (.app (.const nested _) (.const second [])) (.const third []))) =>
    unless io == ``IO && prod == ``Prod && nested == ``Prod do
      throwError "borrowed scan requires an audited product result"
    if first == ``UInt8 && second == ``UInt64 && third == ``UInt64 then
      return (parameters, "IO (UInt8 × UInt64 × UInt64)")
    if first == ``UInt64 && second == ``UInt64 && third == ``Bool then
      return (parameters, "IO (UInt64 × UInt64 × Bool)")
    throwError "borrowed scan requires an audited product result"
  | .app (.const io _) (.app (.app (.const prod _) (.const first [])) (.const second [])) =>
    unless io == ``IO && prod == ``Prod && first == ``USize && second == ``USize do
      throwError "borrowed scan requires an audited product result"
    return (parameters, "IO (USize × USize)")
  | _ => throwError "borrowed scan requires a bounded machine-width result"

private def isBorrowedTokenCallback (parameters : List String) (result : String)
    (callback : List String) (callbackResult : String) : Bool :=
  let indices := fun n => List.replicate n "USize"
  result == "IO UInt64" && (
    (parameters == indices 2 && callback == indices 5 && callbackResult == "IO Unit") ||
    (parameters == indices 3 && (
      (callback == indices 2 && callbackResult == "IO UInt64") ||
      ((callback == indices 4 || callback == ["USize", "UInt8"] ++ indices 5) && callbackResult == "IO Unit"))) ||
    (parameters == indices 3 ++ ["UInt8"] && (callback == indices 2 || callback == indices 5) &&
      callbackResult == "IO Unit"))

elab "#describe " "borrowedQueryScan" fn:ident callback:ident : command => liftTermElabM do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let callbackName ← realizeGlobalConstNoOverloadWithInfo callback
  let env ← getEnv
  let some moduleIdx := env.getModuleIdxFor? name
    | throwError "expected an imported declaration: {name}"
  let moduleName := env.allImportedModuleNames[moduleIdx.toNat]!
  unless env.getModuleIdxFor? callbackName == some moduleIdx do
    throwError "borrowedQueryScan callback must belong to the operation's imported module"
  let (parameters, result) ← describeBorrowedMachineFunction (← getConstInfo name).type
  let (queryParameters, queryResult) ← describeBorrowedMachineFunction (← getConstInfo callbackName).type
  unless (parameters == ["USize", "USize", "USize", "Int", "Int", "Bool"] &&
      result == "ParserProofs.SourcePositions.Window" &&
      queryParameters == ["USize", "USize"] && queryResult == "USize") ||
      (parameters == ["USize", "USize", "Bool"] &&
      (result == "Option (Nat × Array UInt64)" || result == "UInt64") &&
      queryParameters == ["USize", "USize"] && queryResult == "UInt8") ||
      (parameters == ["USize", "Array UInt32"] && result == "IO (Array UInt32)" &&
      queryParameters == ["USize", "UInt32"] && queryResult == "IO (Array (UInt32 × Bool))") ||
      (parameters == ["USize", "UInt32"] && result == "IO (Array UInt32)" &&
      queryParameters == ["USize", "UInt32", "Bool"] && queryResult == "IO (Array UInt32)") ||
      (parameters == ["USize"] && result == "IO UInt64" &&
      queryParameters == ["USize", "UInt8"] && queryResult == "IO UInt8") ||
      (parameters == ["USize", "UInt8", "UInt8", "UInt8", "UInt8"] && result == "IO Unit" &&
      queryParameters == ["USize", "UInt8", "USize", "USize"] && queryResult == "IO USize") ||
      (parameters == ["USize", "USize"] && result == "UInt64" &&
      queryParameters == ["USize", "USize", "UInt8"] && queryResult == "UInt8") ||
      (parameters == ["USize", "USize", "UInt32"] && result == "USize" &&
      queryParameters == ["USize", "USize", "UInt8"] && queryResult == "UInt64") ||
      (parameters == ["USize", "UInt8", "Bool", "USize"] && result == "IO UInt64" &&
      queryParameters == ["USize", "UInt8", "USize"] && queryResult == "IO Bool") ||
      (parameters == ["USize", "UInt8"] && result == "UInt8" &&
      queryParameters == ["USize", "UInt8", "USize"] && queryResult == "USize") ||
      (parameters == ["USize"] && result == "IO UInt64" &&
      queryParameters == ["USize", "UInt8"] && queryResult == "IO Bool") ||
      (parameters == ["USize", "UInt64"] && result == "UInt64" &&
      queryParameters == ["USize", "UInt8", "UInt64"] && queryResult == "UInt64") ||
      (parameters == ["USize", "UInt8", "UInt64", "UInt64", "USize"] && result == "IO UInt8" &&
      queryParameters == ["USize", "UInt8", "UInt64"] && queryResult == "IO UInt64") ||
      (parameters == ["USize", "USize", "USize", "UInt8"] && result == "IO UInt8" &&
      queryParameters == ["USize", "UInt8", "USize"] && queryResult == "IO UInt8") ||
      ((parameters == ["USize", "UInt8", "USize", "USize"] || parameters == ["USize", "USize", "UInt8", "UInt8"]) &&
      result == "IO UInt64" &&
      queryParameters == ["USize", "UInt8", "USize"] && queryResult == "IO UInt8") ||
      (parameters == ["UInt8", "USize", "USize"] && result == "UInt8" &&
      queryParameters == ["USize", "USize"] && queryResult == "UInt8") ||
      isBorrowedTokenCallback parameters result queryParameters queryResult ||
      (parameters == ["USize", "USize", "USize", "USize", "Bool", "Bool"] && result == "IO UInt64" &&
      queryParameters == ["USize", "UInt8", "USize", "USize"] && queryResult == "IO UInt64") ||
      (parameters == ["USize", "Bool", "UInt32", "UInt32"] && result == "Bool" &&
      queryParameters == ["USize", "UInt8", "UInt32", "UInt32", "USize"] && queryResult == "UInt64") ||
      (parameters == ["USize"] && result == "IO UInt64" &&
      queryParameters == ["USize", "UInt8"] && queryResult == "BaseIO UInt8") ||
      (parameters == ["USize", "UInt32", "UInt8", "USize", "USize", "UInt64", "UInt8", "USize"] &&
      result == "BaseIO UInt64" && queryParameters == ["USize", "USize", "USize", "UInt64", "UInt64"] &&
      queryResult == "BaseIO UInt64") ||
      ((parameters == ["USize", "UInt32", "UInt8"] || parameters == ["USize", "UInt32", "UInt8", "UInt32", "UInt8"]) &&
      result == "IO UInt64" && queryParameters == ["USize", "UInt8", "UInt32"] && queryResult == "IO UInt64") do
    throwError "borrowedQueryScan requires an audited explicit operation/callback IO shape"
  let query := Json.mkObj [("function", toJson callbackName.toString),
    ("parameters", toJson queryParameters), ("result", toJson queryResult)]
  let signature := Json.mkObj [("abi", toJson "borrowedQueryScan"), ("function", toJson name.toString),
    ("parameters", toJson parameters), ("result", toJson result), ("callback", query)]
  IO.println (Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]).compress

private def describeBorrowedMultiQueries (fn : Syntax) (queries : Array Syntax)
    (transform : Option Syntax) : TermElabM Unit := do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let env ← getEnv
  let some moduleIdx := env.getModuleIdxFor? name
    | throwError "expected an imported declaration: {name}"
  let moduleName := env.allImportedModuleNames[moduleIdx.toNat]!
  let (parameters, result) ← describeBorrowedMachineFunction (← getConstInfo name).type
  let names ← queries.mapM fun callback => realizeGlobalConstNoOverloadWithInfo callback
  let sharedTokens := name == `ParserProofs.Runtime.LambdaArrowSelectionFFI.lambdaArrowSelectionFrom &&
    names == #[`TypeArguments.FFI.readToken, `ParserProofs.Runtime.LambdaArrowSelectionFFI.prefixValid]
  let shapes ← names.mapM fun callback => do
    unless (sharedTokens && callback == `TypeArguments.FFI.readToken) || env.getModuleIdxFor? callback == some moduleIdx do
      throwError "borrowedMultiQueryScan callbacks must belong to the operation's imported module"
    describeBorrowedMachineFunction (← getConstInfo callback).type
  let transformField ← match transform with
    | none =>
      unless parameters == ["USize", "UInt64", "UInt32", "UInt64"] && result == "IO UInt64" &&
          shapes == #[(["USize", "UInt64"], "UInt32"), (["USize", "UInt64", "UInt32"], "UInt64")] ||
          sharedTokens && parameters == ["USize", "USize"] && result == "UInt64" &&
          shapes == #[(["USize", "USize"], "UInt32"), (["USize", "USize"], "UInt8")] ||
          parameters == ["USize", "USize"] && result == "IO UInt64" &&
          shapes == #[(["USize", "USize"], "UInt64"), (["USize", "Bool", "USize"], "IO UInt64"),
            (["USize", "Bool", "USize", "UInt64"], "IO Unit")] ||
          parameters == ["USize", "USize"] && result == "IO UInt64" &&
          shapes == #[(["USize"], "IO USize"), (["USize", "USize"], "IO UInt64")] ||
          parameters == ["USize", "USize"] && result == "IO Unit" &&
          shapes == #[(["USize", "USize"], "IO UInt8"), (["USize", "USize", "USize"], "IO Bool"),
            (["USize", "USize", "USize"], "IO Unit")] ||
          parameters == ["USize", "UInt64", "UInt64"] && result == "UInt64" &&
          shapes == #[(["USize", "UInt64"], "UInt64"), (["USize", "UInt64", "UInt64"], "UInt8")] ||
          parameters == ["USize", "UInt32"] && result == "IO UInt64" &&
          shapes == #[(["USize", "UInt8", "UInt64"], "IO UInt64"), (["USize", "UInt32", "UInt32"], "IO Unit")] ||
          parameters == ["USize", "UInt32", "UInt32", "Bool"] && result == "IO Unit" &&
          shapes == #[(["USize", "UInt8", "UInt32"], "IO UInt64"), (["USize", "Bool", "UInt32"], "IO Unit")] ||
          parameters == ["USize", "UInt64", "UInt64"] && result == "IO Unit" &&
          shapes == #[(["USize", "UInt8", "UInt32"], "IO UInt64"), (["USize", "UInt8", "UInt32"], "IO Unit")] ||
          parameters == ["USize", "UInt32", "UInt8", "UInt64"] && result == "UInt8" &&
          shapes == #[(["USize", "UInt32"], "UInt64"), (["USize", "UInt32", "USize"], "UInt64")] ||
          parameters == ["USize", "UInt32"] && result == "IO Bool" &&
          shapes == #[(["USize", "UInt32"], "IO UInt64"), (["USize", "USize"], "IO UInt32")] ||
          parameters == ["USize", "UInt8", "UInt32", "UInt32"] && result == "IO UInt64" &&
          shapes == #[(["USize", "UInt32"], "IO UInt64"), (["USize", "UInt32", "USize"], "IO UInt64"),
            (["USize"], "IO Bool"), (["USize", "UInt32"], "IO Unit")] ||
          parameters == ["USize", "UInt32"] && result == "IO UInt64" &&
          shapes == #[(["USize", "UInt32"], "IO UInt64"), (["USize", "UInt32", "USize"], "IO UInt32")] ||
          parameters == ["USize", "UInt64", "USize", "USize"] && result == "IO Bool" &&
          shapes == #[(["USize", "UInt64"], "IO UInt64"), (["USize", "USize"], "IO UInt64"),
            (["USize", "UInt64", "Bool"], "IO Bool")] ||
          parameters == ["USize", "UInt64"] && result == "UInt64" &&
          shapes == #[(["USize", "UInt64"], "UInt64"), (["USize", "USize"], "UInt64")] ||
          (parameters == ["USize", "USize", "USize"] || parameters == ["USize", "UInt64", "USize", "USize"]) && result == "IO UInt64" &&
          shapes == #[(["USize", "USize"], "UInt64"), (["USize", "UInt8", "UInt64", "UInt64"], "IO UInt64")] ||
          parameters == ["USize", "USize"] && result == "IO Unit" &&
          shapes == #[(["USize", "USize"], "UInt64"), (["USize", "UInt64"], "IO USize"),
            (["USize", "USize"], "IO UInt64"), (["USize", "UInt32"], "IO Unit")] ||
          parameters == ["USize", "USize", "UInt64", "UInt64"] && result == "IO Unit" &&
          shapes == #[(["USize", "USize"], "UInt32"), (["USize", "UInt32"], "IO USize"),
            (["USize", "USize"], "IO UInt32"), (["USize", "UInt8", "UInt32"], "IO Unit")] ||
          parameters == ["USize", "USize"] && result == "IO UInt64" &&
          shapes == #[(["USize", "USize"], "UInt32"), (["USize"], "IO UInt8"),
            (["USize", "UInt8", "UInt32"], "IO UInt8"), (["USize", "UInt32"], "IO Bool")] ||
          parameters == ["USize", "USize", "UInt8", "UInt8"] && result == "IO UInt64" &&
          shapes == #[(["USize", "USize", "USize"], "UInt8"), (["USize", "UInt64"], "IO Unit")] ||
          parameters == ["USize", "USize", "Bool"] && result == "IO UInt64" &&
          shapes == #[(["USize", "USize"], "UInt8"), (["USize", "USize", "USize"], "Bool"),
            (["USize", "UInt64"], "IO Unit")] ||
          parameters == ["USize", "UInt64"] && result == "IO UInt64" &&
          shapes == #[(["USize", "UInt64", "UInt64"], "IO (UInt8 × UInt64 × UInt64)"),
            (["USize", "UInt64"], "IO Bool")] ||
          parameters == ["USize", "UInt8", "UInt64"] && result == "IO UInt64" &&
          shapes == #[(["USize", "UInt8", "UInt64", "UInt64"], "IO UInt64"),
            (["USize", "UInt64", "UInt64"], "IO Unit")] ||
          parameters == ["USize", "UInt8", "USize", "USize"] && result == "IO (Option String)" &&
          shapes == #[(["USize", "USize"], "UInt64"), (["USize", "UInt64"], "IO (Option String)")] ||
          parameters == ["USize", "USize", "UInt64", "UInt8"] && result == "IO UInt64" &&
          shapes == #[(["USize", "USize"], "UInt64"), (["USize", "UInt8", "USize"], "IO ByteArray"),
            (["USize", "USize"], "IO UInt64")] ||
          parameters == ["USize", "USize", "UInt32"] && result == "IO Bool" &&
          shapes == #[(["USize", "USize"], "UInt64"), (["USize", "USize"], "UInt32"),
            (["USize", "USize"], "UInt32"), (["USize", "UInt32", "UInt32"], "Bool"),
            (["USize", "UInt8", "USize", "UInt32", "UInt32"], "IO Unit")] ||
          parameters == ["USize", "USize", "USize"] && result == "IO Unit" &&
          shapes == #[(["USize", "USize"], "UInt64"), (["USize", "USize"], "IO (UInt64 × UInt64 × Bool)"),
            (["USize", "UInt64"], "IO (USize × USize)"), (["USize", "UInt64", "Bool"], "IO Unit"),
            (["USize", "UInt64"], "IO Unit")] do
        throwError "borrowedMultiQueryScan requires an audited ordered callback shape"
      pure []
    | some transform =>
      let transformName ← realizeGlobalConstNoOverloadWithInfo transform
      unless env.getModuleIdxFor? transformName == some moduleIdx do
        throwError "borrowedMultiQueryScan transform must belong to the operation's imported module"
      let (inputs, output) ← describeBorrowedMachineFunction (← getConstInfo transformName).type
      unless parameters == ["USize", "UInt8", "Bool", "Bool", "Bool", "Bool", "Bool", "UInt64", "UInt64", "UInt64"] &&
          result == "IO UInt64" && shapes == #[(["USize"], "IO Bool"), (["USize", "UInt64", "Bool"], "IO Bool")] &&
          inputs == ["UInt8", "UInt64", "UInt64"] && output == "Bool" do
        throwError "borrowedMultiQueryScan requires an audited transformed callback shape"
      pure [("transform", Json.mkObj [("function", toJson transformName.toString),
        ("parameters", toJson inputs), ("result", toJson output)])]
  let callbacks := (names.zip shapes).map fun (callback, inputs, output) =>
    Json.mkObj [("function", toJson callback.toString),
      ("parameters", toJson inputs), ("result", toJson output)]
  let signature := Json.mkObj ([("abi", toJson "borrowedMultiQueryScan"), ("function", toJson name.toString),
    ("parameters", toJson parameters), ("result", toJson result), ("callbacks", Json.arr callbacks)] ++ transformField)
  IO.println (Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]).compress

elab "#describe " "borrowedMultiQueryScan" fn:ident first:ident second:ident : command => liftTermElabM do
  describeBorrowedMultiQueries fn #[first, second] none

elab "#describe " "borrowedMultiQueryScan" fn:ident first:ident second:ident third:ident : command => liftTermElabM do
  let thirdName ← realizeGlobalConstNoOverloadWithInfo third
  let operationName ← realizeGlobalConstNoOverloadWithInfo fn
  let env ← getEnv
  if env.getModuleIdxFor? thirdName != env.getModuleIdxFor? operationName then
    throwError "borrowedMultiQueryScan transform or callback must belong to the operation's imported module"
  let (inputs, output) ← describeBorrowedMachineFunction (← getConstInfo thirdName).type
  if (inputs == ["USize", "USize"] && output == "IO UInt64") ||
      (inputs == ["USize", "Bool", "USize", "UInt64"] && output == "IO Unit") ||
      (inputs == ["USize", "UInt64", "Bool"] && output == "IO Bool") ||
      (inputs == ["USize", "USize", "USize"] && output == "IO Unit") ||
      (inputs == ["USize", "UInt64"] && output == "IO Unit") then
    describeBorrowedMultiQueries fn #[first, second, third] none
  else
    describeBorrowedMultiQueries fn #[first, second] (some third)

elab "#describe " "borrowedMultiQueryScan" fn:ident first:ident second:ident third:ident fourth:ident : command => liftTermElabM do
  describeBorrowedMultiQueries fn #[first, second, third, fourth] none

elab "#describe " "borrowedMultiQueryScan" fn:ident first:ident second:ident third:ident fourth:ident fifth:ident : command => liftTermElabM do
  describeBorrowedMultiQueries fn #[first, second, third, fourth, fifth] none

private def describeBorrowedByteOperation (abi : String) (fn : Syntax) (callbacks : Array Syntax) : TermElabM Unit := do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let env ← getEnv
  let some moduleIdx := env.getModuleIdxFor? name
    | throwError "expected an imported declaration: {name}"
  let moduleName := env.allImportedModuleNames[moduleIdx.toNat]!
  let (parameters, result) ← describeBorrowedMachineFunction (← getConstInfo name).type
  let shapes := if abi == "borrowedByteScan" then
    if callbacks.size == 2 && parameters == ["USize", "USize"] && result == "ByteArray" then
      #[ (["USize", "USize"], "UInt8"), (["USize", "USize"], "UInt32") ]
    else #[]
  else if result != "IO UInt64" then #[]
  else if callbacks.size == 3 && parameters == ["USize", "UInt64", "UInt64", "UInt64"] then
    #[ (["USize", "UInt64"], "UInt8"),
       (["USize", "UInt64", "UInt64", "UInt64", "UInt64", "UInt16", "UInt32", "UInt32"], "IO Unit"),
       (["USize", "UInt64", "UInt64"], "IO Unit") ]
  else if callbacks.size == 4 && parameters == ["USize", "USize", "USize"] then
    #[ (["USize", "USize"], "UInt8"),
       (["USize", "UInt16"], "Bool"),
       (["USize", "USize", "USize"], "IO Unit"),
       (["USize", "USize", "USize", "USize", "USize"], "IO Unit") ]
  else #[]
  if shapes.isEmpty then
    throwError "{abi} requires an audited operation shape"
  let names ← callbacks.mapM fun callback => realizeGlobalConstNoOverloadWithInfo callback
  let schema ← names.zipIdx |>.mapM fun (callback, i) => do
    unless env.getModuleIdxFor? callback == some moduleIdx do
      throwError "{abi} callbacks must belong to the operation's imported module"
    let (inputs, output) ← describeBorrowedMachineFunction (← getConstInfo callback).type
    unless (inputs, output) == shapes[i]! do
      throwError "{abi} requires an audited callback shape"
    return Json.mkObj [("function", toJson callback.toString),
      ("parameters", toJson inputs), ("result", toJson output)]
  let signature := Json.mkObj [("abi", toJson abi), ("function", toJson name.toString),
    ("parameters", toJson parameters), ("result", toJson result), ("callbacks", Json.arr schema)]
  IO.println (Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]).compress

elab "#describe " "borrowedByteScan" fn:ident read:ident word:ident : command =>
  liftTermElabM (describeBorrowedByteOperation "borrowedByteScan" fn #[read, word])

elab "#describe " "borrowedByteEventScan" fn:ident read:ident emit:ident write:ident : command =>
  liftTermElabM (describeBorrowedByteOperation "borrowedByteEventScan" fn #[read, emit, write])

elab "#describe " "borrowedByteEventScan" fn:ident read:ident matchesName:ident write:ident emit:ident : command =>
  liftTermElabM (describeBorrowedByteOperation "borrowedByteEventScan" fn #[read, matchesName, write, emit])

elab "#describe " abi:ident fn:ident : command => liftTermElabM do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let env ← getEnv
  let some moduleIdx := env.getModuleIdxFor? name
    | throwError "expected an imported declaration: {name}"
  let moduleName := env.allImportedModuleNames[moduleIdx.toNat]!
  if abi.getId == `borrowedScalarEventScan then
    -- Borrowed source bytes plus synchronous host classifier/event callbacks.
    -- IO Unit is consumed exactly once by the generated C entry.
    let .forallE _ (.const context []) (.forallE _ (.const count []) (.app (.const io _) (.const result [])) .default) .default :=
      (← getConstInfo name).type
      | throwError "borrowedScalarEventScan requires (USize, USize) -> IO Unit"
    unless context == ``USize && count == ``USize && io == ``IO && result == ``Unit do
      throwError "borrowedScalarEventScan requires (USize, USize) -> IO Unit"
    let signature := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
      ("parameters", toJson (["USize", "USize"] : List String)), ("result", toJson "IO Unit")]
    IO.println (Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]).compress
    return
  if abi.getId == `borrowedScalarScan then
    -- Synchronous borrowed byte scan, with the byte classifier supplied by
    -- the generated C transport. No materialized ByteArray or IO result.
    let .forallE _ (.const context []) (.forallE _ (.const count []) (.forallE _ (.const mode []) (.const result []) .default) .default) .default :=
      (← getConstInfo name).type
      | throwError "borrowedScalarScan requires (USize, USize, UInt8) -> USize"
    unless context == ``USize && count == ``USize && mode == ``UInt8 && result == ``USize do
      throwError "borrowedScalarScan requires (USize, USize, UInt8) -> USize"
    let signature := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
      ("parameters", toJson (["USize", "USize", "UInt8"] : List String)), ("result", toJson "USize")]
    IO.println (Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]).compress
    return
  if abi.getId == `borrowedTokenScan then
    -- Only explicit, bounded machine-width inputs are admissible. The
    -- generator independently matches each operation to its shipped shape.
    let mut parameters : List String := []
    let mut resultType := (← getConstInfo name).type
    for _ in [:6] do
      match resultType with
      | .forallE _ (.const field []) tail .default =>
        if field == ``USize then
          parameters := parameters ++ ["USize"]
        else if field == ``UInt8 then
          parameters := parameters ++ ["UInt8"]
        else break
        resultType := tail
      | _ => break
    let result := match resultType with
      | .const value [] => if value == ``UInt64 then "UInt64" else ""
      | .app (.const io _) (.const value []) =>
        if io == ``IO && value == ``UInt64 then "IO UInt64" else ""
      | _ => ""
    let machineWordShapes := [
      ["USize", "USize"], ["USize", "USize", "USize"],
      ["USize", "USize", "USize", "USize"],
      ["USize", "USize", "USize", "UInt8", "UInt8"],
      ["USize", "USize", "USize", "USize", "UInt8", "UInt8"]]
    unless (result == "IO UInt64" && machineWordShapes.contains parameters) ||
        (result == "UInt64" && parameters == ["USize", "USize", "USize"]) do
      throwError "borrowedTokenScan requires (USize, USize) -> IO UInt64 or an audited start/flag/result shape"
    let signature := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
      ("parameters", toJson parameters), ("result", toJson result)]
    IO.println (Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]).compress
    return
  let .forallE _ (.const arg []) (.const result []) _ := (← getConstInfo name).type
    | throwError "expected one record parameter and one record result"
  let signature := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
    ("input", ← describeRecord arg), ("output", ← describeRecord result)]
  let schema := Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]
  IO.println schema.compress

private def describeBorrowedTwoByteEvents (fn : Syntax) (callbacks : Array Syntax) : TermElabM Unit := do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let env ← getEnv
  let some moduleIdx := env.getModuleIdxFor? name
    | throwError "expected an imported declaration: {name}"
  let moduleName := env.allImportedModuleNames[moduleIdx.toNat]!
  let (parameters, result) ← describeBorrowedMachineFunction (← getConstInfo name).type
  let spanScan := callbacks.size == 2 && parameters == ["USize", "USize"]
  let numericScan := callbacks.size == 2 && parameters == ["USize", "USize", "USize", "USize"]
  unless (spanScan && result == "BaseIO UInt8") || (numericScan && result == "BaseIO UInt64") do
    throwError "borrowedByteEventScan requires an audited operation shape"
  let shapes := if spanScan then
    #[ (["USize", "USize"], "UInt8"), (["USize", "USize", "USize"], "BaseIO UInt8") ]
  else
    #[ (["USize", "USize"], "UInt8"), (["USize", "UInt64"], "BaseIO UInt8") ]
  let names ← callbacks.mapM fun callback => realizeGlobalConstNoOverloadWithInfo callback
  let schema ← names.zipIdx |>.mapM fun (callback, i) => do
    unless env.getModuleIdxFor? callback == some moduleIdx do
      throwError "borrowedByteEventScan callbacks must belong to the operation's imported module"
    let (inputs, output) ← describeBorrowedMachineFunction (← getConstInfo callback).type
    unless (inputs, output) == shapes[i]! do
      throwError "borrowedByteEventScan requires an audited callback shape"
    return Json.mkObj [("function", toJson callback.toString),
      ("parameters", toJson inputs), ("result", toJson output)]
  let signature := Json.mkObj [("abi", toJson "borrowedByteEventScan"), ("function", toJson name.toString),
    ("parameters", toJson parameters), ("result", toJson result), ("callbacks", Json.arr schema)]
  IO.println (Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]).compress

elab "#describe " "borrowedByteEventScan" fn:ident read:ident emit:ident : command =>
  liftTermElabM (describeBorrowedTwoByteEvents fn #[read, emit])
