import Lean

open Lean Meta Elab Command

private def describeEnum (field : Name) (enumName : Name) : MetaM Json := do
  let env ← getEnv
  if isPrivateName enumName then
    throwError "unsupported field {field}: private inductive {enumName}"
  if (getStructureInfo? env enumName).isSome then
    throwError "unsupported field {field}: {enumName}"
  let some (.inductInfo indVal) := env.find? enumName
    | throwError "unsupported field {field}: {enumName}"
  unless indVal.numParams == 0 && indVal.numIndices == 0 && !indVal.isRec && !indVal.ctors.isEmpty do
    throwError "unsupported field {field}: inductive {enumName} must be a non-empty simple enumeration"
  let cases ← indVal.ctors.toArray.mapM fun ctor => do
    let ctorInfo ← getConstInfoCtor ctor
    unless ctorInfo.numParams == 0 && ctorInfo.numFields == 0 do
      throwError "unsupported field {field}: inductive {enumName} constructor {ctor} must not take fields"
    match ctor.replacePrefix enumName .anonymous with
    | .str .anonymous caseName => return caseName
    | _ => throwError "unsupported field {field}: unexpected constructor name {ctor}"
  return Json.mkObj [
    ("kind", toJson "enum"),
    ("name", toJson enumName.toString),
    ("cases", toJson cases)
  ]

private def describeOptionInner (field : Name) (type : Expr) : MetaM Json := do
  match type with
  | .const scalar [] =>
    if [``Bool, ``Nat, ``UInt8, ``UInt16, ``UInt32, ``UInt64].contains scalar then
      return toJson scalar.toString
    else if scalar == ``ByteArray then
      throwError "unsupported field {field}: Option ByteArray is not supported"
    else
      describeEnum field scalar
  | _ => throwError "unsupported field {field}: Option ({type})"

private def describeFieldType (field : Name) (type : Expr) : MetaM Json := do
  match type with
  | .const scalar [] =>
    if [``Bool, ``Nat, ``UInt8, ``UInt16, ``UInt32, ``UInt64, ``ByteArray].contains scalar then
      return toJson scalar.toString
    else
      describeEnum field scalar
  | .app (.const wrapper _) inner =>
    if wrapper == ``Option then
      let innerJson ← describeOptionInner field inner
      return Json.mkObj [("kind", toJson "option"), ("inner", innerJson)]
    else if wrapper == ``Array then
      match inner with
      | .const elem [] =>
        if elem == ``UInt64 then
          return toJson "Array UInt64"
        else throwError "unsupported field {field}: {type}"
      | _ => throwError "unsupported field {field}: {type}"
    else if wrapper == ``List then
      match inner with
      | .const elem [] =>
        if elem == ``Nat then
          return toJson "List Nat"
        else throwError "unsupported field {field}: {type}"
      | _ => throwError "unsupported field {field}: {type}"
    else throwError "unsupported field {field}: {type}"
  | _ => throwError "unsupported field {field}: {type}"

private def describeRecord (name : Name) : MetaM Json := do
  let some info := getStructureInfo? (← getEnv) name
    | throwError "{name} must be a record"
  let fields ← info.fieldNames.mapM fun field => do
    let type := (← getConstInfo (name ++ field)).type.getForallBody
    return Json.arr #[toJson field.toString, ← describeFieldType field type]
  if fields.isEmpty then throwError "empty record {name}"
  return Json.mkObj [("name", toJson name.toString), ("fields", Json.arr fields)]

elab "#describe " abi:ident fn:ident : command => liftTermElabM do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let env ← getEnv
  let some moduleIdx := env.getModuleIdxFor? name
    | throwError "expected an imported declaration: {name}"
  let moduleName := env.allImportedModuleNames[moduleIdx.toNat]!
  let .forallE _ (.const arg []) (.const result []) _ := (← getConstInfo name).type
    | throwError "expected one record parameter and one record result"
  let signature := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
    ("input", ← describeRecord arg), ("output", ← describeRecord result)]
  let schema := Json.mkObj [("module", toJson moduleName.toString), ("signature", signature)]
  IO.println schema.compress
