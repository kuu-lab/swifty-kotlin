import ParserProofs.JVMUnsignedConversions

namespace ParserProofs.Runtime.JVMUnsignedTemporary

structure Input where
  use : UInt8
  nullableUnsignedArray : UInt8
  typesDiffer : UInt8
  calleeSuspend : UInt8
  inlineContinuation : UInt8
  arrayHasUnsignedName : UInt8

structure Result where
  tag : UInt8

private def decodeUse (input : Input) : Option JVMUnsignedConversions.TemporaryUse :=
  match input.use.toNat with
  | 0 => some (.call (input.typesDiffer != 0) (input.calleeSuspend != 0) (input.inlineContinuation != 0))
  | 1 => some .arrayLoad
  | 2 => some (.arrayStore (input.arrayHasUnsignedName != 0))
  | 3 => some .print
  | 4 => some (.returnValue (input.inlineContinuation != 0))
  | _ => none

-- @describe scalar
def run (input : Input) : Result :=
  match decodeUse input with
  | none => ⟨255⟩
  | some use =>
    match JVMUnsignedConversions.temporary (input.nullableUnsignedArray != 0) use with
    | .unchanged => ⟨0⟩
    | .declaredResult => ⟨1⟩
    | .boxedArray => ⟨2⟩
    | .nullableObject => ⟨3⟩

end ParserProofs.Runtime.JVMUnsignedTemporary
