import ParserProofs.InlineUnboxedArgument

namespace ParserProofs.Runtime.InlineUnboxedArgumentFFI

open ParserProofs.InlineUnboxedArgument

@[extern "kswiftk_lean_inline_argument_read_definition"]
private opaque readDefinitionWord (context : USize) (index : UInt64) (value : UInt32) : UInt64

@[extern "kswiftk_lean_inline_argument_read_callee"]
private opaque readCallee (context : USize) (index : UInt64) : UInt32

-- The high 32 bits carry the definition tag, and the low 32 bits carry the source ID or callee ID.
private def readDefinition (context : USize) : ReadDefinition := fun index value =>
  let word := readDefinitionWord context index.toUInt64 value
  match word >>> 32 with
  | 1 => some (.copy word.toUInt32)
  | 2 => some (.call word.toUInt32)
  | _ => none

@[export kswiftk_lean_inline_unboxed_argument_compute]
def compute (context : USize) (instructionCount : UInt64) (argument : UInt32)
    (calleeCount : UInt64) : IO UInt64 := do
  let mut callees := []
  for index in [:calleeCount.toNat] do
    callees := readCallee context index.toUInt64 :: callees
  return if alreadyUnboxed (readDefinition context) instructionCount.toNat callees argument then 1 else 0

end ParserProofs.Runtime.InlineUnboxedArgumentFFI
