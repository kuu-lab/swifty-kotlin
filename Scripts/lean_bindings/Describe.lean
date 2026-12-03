import Lean
import ParserProofs.Runtime.BoxingDecision
import ParserProofs.Runtime.PoolPlacement

open Lean Meta Elab Command

private def describeRecord (name : Name) : MetaM Json := do
  let some info := getStructureInfo? (← getEnv) name
    | throwError "{name} must be a record"
  let fields ← info.fieldNames.mapM fun field => do
    let type := (← getConstInfo (name ++ field)).type.getForallBody
    let .const scalar [] := type | throwError "unsupported field {field}: {type}"
    unless [``Bool, ``Nat, ``UInt8, ``UInt16, ``UInt32, ``UInt64].contains scalar do
      throwError "unsupported field {field}: {type}"
    return Json.arr #[toJson field.toString, toJson scalar.toString]
  if fields.isEmpty then throwError "empty record {name}"
  return Json.mkObj [("name", toJson name.toString), ("fields", Json.arr fields)]

elab "#describe " abi:ident fn:ident : command => liftTermElabM do
  let name ← realizeGlobalConstNoOverloadWithInfo fn
  let .forallE _ (.const arg []) (.const result []) _ := (← getConstInfo name).type
    | throwError "expected one record parameter and one record result"
  let schema := Json.mkObj [("abi", toJson abi.getId.toString), ("function", toJson name.toString),
    ("input", ← describeRecord arg), ("output", ← describeRecord result)]
  IO.println schema.compress

#describe word ParserProofs.Runtime.BoxingDecision.run
#describe scalar ParserProofs.Runtime.PoolPlacement.run
