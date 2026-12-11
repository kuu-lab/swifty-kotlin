import Lean

open Lean Meta Elab Command

private def describeRecord (name : Name) : MetaM Json := do
  let some info := getStructureInfo? (← getEnv) name
    | throwError "{name} must be a record"
  let fields ← info.fieldNames.mapM fun field => do
    let type := (← getConstInfo (name ++ field)).type.getForallBody
    match type with
    | .const scalar [] =>
      unless [``Bool, ``Nat, ``UInt8, ``UInt16, ``UInt32, ``UInt64, ``ByteArray].contains scalar do
        throwError "unsupported field {field}: {type}"
      return Json.arr #[toJson field.toString, toJson scalar.toString]
    | .app (.const arr _) (.const elem []) =>
      if arr == ``Array && elem == ``UInt64 then
        return Json.arr #[toJson field.toString, toJson "Array UInt64"]
      else if arr == ``List && elem == ``Nat then
        return Json.arr #[toJson field.toString, toJson "List Nat"]
      else throwError "unsupported field {field}: {type}"
    | _ => throwError "unsupported field {field}: {type}"
  if fields.isEmpty then throwError "empty record {name}"
  return Json.mkObj [("name", toJson name.toString), ("fields", Json.arr fields)]

elab "#describe " abi:ident fn:ident : command => liftTermElabM do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let .forallE _ (.const arg []) (.const result []) _ := (← getConstInfo name).type
    | throwError "expected one record parameter and one record result"
  let schema := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
    ("input", ← describeRecord arg), ("output", ← describeRecord result)]
  let env ← getEnv
  let some moduleIdx := env.getModuleIdxFor? name
    | throwError "{name} must be defined in an imported module"
  let moduleName := env.allImportedModuleNames[moduleIdx.toNat]!
  -- Keep the import path out of the operation schema used to derive ABI identifiers.
  IO.println (Json.mkObj [("module", toJson moduleName.toString), ("operation", schema)]).compress
