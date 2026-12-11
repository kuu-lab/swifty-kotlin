import ParserProofs.EnumEntryConstructorInitialization

namespace ParserProofs.Runtime.EnumEntryConstructorInitializationFFI

open ParserProofs

@[extern "kswiftk_lean_enum_entry_initialization_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_enum_entry_initialization_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readParameters (context : USize) (count : Nat) : IO (List EnumEntryConstructorParameter) := do
  let mut parameters := []
  for index in [0:count] do
    let base := 1 + 3 * index
    parameters := {
      supplied := (readWord context (UInt64.ofNat base)).toNat != 0
      isVararg := (readWord context (UInt64.ofNat (base + 1))).toNat != 0
      hasDefault := (readWord context (UInt64.ofNat (base + 2))).toNat != 0
    } :: parameters
  return parameters.reverse

@[export kswiftk_lean_enum_entry_initialization_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount == 0 then return failure
  let parameterCount := (readWord context 0).toNat
  if inputCount.toNat != 1 + 3 * parameterCount then return failure
  let parameters ← readParameters context parameterCount
  let evaluationOrder := enumEntryConstructorDefaultEvaluationOrder parameters
  writeWord context (UInt64.ofNat evaluationOrder.length)
  for index in evaluationOrder do
    writeWord context (UInt64.ofNat index)
  return UInt64.ofNat (evaluationOrder.length + 1)

end ParserProofs.Runtime.EnumEntryConstructorInitializationFFI
