import ParserProofs.Contracts.RuntimeABISnapshot

set_option warningAsError true

open Lean ParserProofs.Contracts.RuntimeABISnapshot

private def requireOk : Except String α → IO α
  | .ok result => pure result
  | .error reason => throw (IO.userError reason)

private def requireError (expected : String) (result : Except String α) : IO Unit :=
  match result with
  | .error reason => unless reason.endsWith expected do
      throw (IO.userError s!"expected {expected}, got {reason}")
  | .ok _ => throw (IO.userError s!"expected {expected}, input accepted")

private def llvmName (type : LLVMType) : String :=
  match type.kind with
  | .void => "void"
  | .integer => s!"i{type.bitWidth}"
  | .float => "float"
  | .double => "double"
  | .pointer => "ptr"

private def llvmDeclaration (name : String) (call : CallType) : String :=
  let parameters := ", ".intercalate (call.parameters.toList.map fun parameter => llvmName parameter.type)
  s!"declare {llvmName call.returnType} @{name}({parameters})"

private def llvmCall (name : String) (call : CallType) (operands : Array String) : IO String := do
  unless operands.size == call.parameters.size do
    throw (IO.userError s!"wrong number of link fixture operands for {name}")
  let arguments := (call.parameters.zip operands).toList.map fun (parameter, operand) =>
    s!"{llvmName parameter.type} {operand}"
  pure s!"call {llvmName call.returnType} @{name}({", ".intercalate arguments})"

def main (arguments : List String) : IO Unit := do
  let [path, version, width, callerPath] := arguments
    | throw (IO.userError "expected fixture path, ABI spec version, pointer width, and IR fixture path")
  let layout ← requireOk (fromJson? (α := TargetLayout) (toJson (width.toNat?.getD 0)))
  let fixture ← requireOk (Json.parse (← IO.FS.readFile path))
  let source ← requireOk (fixture.getObjVal? "snapshot")
  let snapshot ← requireOk (readCurrent source version layout)
  unless toJson snapshot == source do
    throw (IO.userError "Runtime ABI declarations changed during the Lean round trip")
  let expected ← requireOk (fixture.getObjValAs? (Array Json) "calls")
  unless snapshot.declarations.size == expected.size do
    throw (IO.userError "declaration count differs")
  let cTypes ← requireOk (fixture.getObjValAs? (Array CType) "cTypes")
  let expectedTypes ← requireOk (fixture.getObjValAs? (Array Json) "llvmTypes")
  unless cTypes.map (toJson ∘ CType.llvmType layout) == expectedTypes do
    throw (IO.userError "C type mappings differ")

  -- These entry points can report Kotlin failures from traversal and callbacks.
  for name in ["kk_sequence_box_iterator", "kk_sequence_iterator_hasNext", "kk_sequence_iterator_next"] do
    let some iteratorOp := snapshot.declarations.find? (·.name == name)
      | throw (IO.userError s!"missing Runtime ABI declaration {name}")
    let iteratorCall ← requireOk (iteratorOp.callType layout 0)
    unless iteratorOp.isThrowing && (iteratorCall.parameters.back?.map (·.role)) == some .thrown do
      throw (IO.userError s!"expected an exception channel at {name}")

  requireError "unsupported Runtime ABI schema version"
    (readCurrent (source.setObjValAs! "schemaVersion" (2 : Nat)) version layout)
  requireError "Runtime ABI spec version mismatch"
    (readCurrent source "stale" layout)
  let wrongLayout := if layout == .pointer32 then TargetLayout.pointer64 else .pointer32
  requireError "Runtime ABI target layout mismatch"
    (readCurrent source version wrongLayout)
  requireError "empty Runtime ABI snapshot"
    (readCurrent (source.setObjValAs! "declarations" (#[] : Array Json)) version layout)
  let declarations ← requireOk (source.getObjValAs? (Array Json) "declarations")
  let some first := declarations[0]?
    | throw (IO.userError "empty fixture")
  let firstName ← requireOk (first.getObjValAs? String "name")
  requireError s!"duplicate Runtime ABI symbol: {firstName}"
    (readCurrent (source.setObjValAs! "declarations" #[first, first]) version layout)
  let namedParameter : Parameter := { name := "value", type := .intptr }
  let repeatedParameter := first.setObjValAs! "parameters" #[namedParameter, namedParameter]
  requireError s!"duplicate Runtime ABI parameter: {firstName}.value"
    (readCurrent (source.setObjValAs! "declarations" #[repeatedParameter]) version layout)
  let unnamedParameter : Parameter := { name := "", type := .intptr }
  let emptyName := first.setObjValAs! "parameters" #[unnamedParameter]
  requireError s!"empty Runtime ABI parameter name: {firstName}"
    (readCurrent (source.setObjValAs! "declarations" #[emptyName]) version layout)
  let unknownType := first.setObjValAs! "returnType" "unknown"
  requireError "unknown Runtime ABI type: unknown"
    (readCurrent (source.setObjValAs! "declarations" #[unknownType]) version layout)

  let some futureState := snapshot.declarations.find? (·.name == "kk_future_getState")
    | throw (IO.userError "missing Runtime ABI declaration kk_future_getState")
  let futureStateCall ← requireOk (futureState.callType layout 0)
  unless !futureState.isThrowing && futureStateCall.parameters.size == 1 &&
      (futureStateCall.parameters[0]?.map (·.role)) == some .value do
    throw (IO.userError "Future state is a nonthrowing lookup on one handle")

  let mut linkDeclarations := #[]
  let mut caller ← IO.FS.readFile callerPath
  for (declaration, expectedCall) in snapshot.declarations.zip expected do
    let name ← requireOk (expectedCall.getObjValAs? String "name")
    let receivers ← requireOk (expectedCall.getObjValAs? Nat "receiverParameterCount")
    let expectedType ← requireOk (expectedCall.getObjVal? "type")
    let call ← requireOk (declaration.callType layout receivers)
    unless name == declaration.name && toJson call == expectedType do
      throw (IO.userError s!"call type differs for {declaration.name}")
    if name == "__kk_string_toInt_radix_flat" || name == "__kk_string_toBigDecimal_flat" then
      unless declaration.isThrowing && (call.parameters.back?.map (·.role)) == some .thrown do
        throw (IO.userError s!"expected a throwing String conversion with an exception slot: {name}")
      -- The effect flag and ABI parameter layout are still independent.
      let hypothetical : Declaration := { declaration with isThrowing := false }
      let hypotheticalCall ← requireOk (hypothetical.callType layout receivers)
      unless toJson hypotheticalCall == toJson call do
        throw (IO.userError s!"effect metadata changed the exception slot layout: {name}")
    if name == "__kk_string_toInt_radix_flat" then
      requireError "invalid parameter __kk_string_toInt_radix_flat.outThrown"
        (declaration.callType layout declaration.parameters.size)
      let mutated : Declaration := { declaration with
        parameters := #[{ name := "outThrown", type := .intptr }]
      }
      requireError "invalid parameter __kk_string_toInt_radix_flat.outThrown" (mutated.callType layout 0)
      let nonFinal : Declaration := { declaration with
        parameters := declaration.parameters.push { name := "extra", type := .intptr }
      }
      requireError "invalid parameter __kk_string_toInt_radix_flat.outThrown" (nonFinal.callType layout 0)
    let operands := match name with
      | "kk_string_from_utf8" => #["@bytes", "6"]
      | "__kk_string_normalize_flat" =>
          #["%fromUtf8", "10", "11", "12", "13", "%outLength", "null", "%outHash"]
      | "__kk_string_toInt_radix_flat" => #["null", "1", "2", "3", "4", "%outThrown"]
      | _ => #[]
    if !operands.isEmpty then
      linkDeclarations := linkDeclarations.push (llvmDeclaration name call)
      caller := caller.replace s!"CALL_{name}" (← llvmCall name call operands)
  unless linkDeclarations.size == 3 do
    throw (IO.userError "missing linker declarations")
  for declaration in linkDeclarations do
    IO.println declaration
  IO.print caller
