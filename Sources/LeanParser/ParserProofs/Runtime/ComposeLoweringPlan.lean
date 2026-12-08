import ParserProofs.ComposeLoweringPlan

namespace ParserProofs.Runtime.ComposeLoweringPlan
open ParserProofs.ComposeLoweringPlan

structure Input where
  instructions : Array UInt64
  hasInjected : Bool
  hasExplicit : Bool

structure Result where
  composer : UInt8
  preambleIndex : UInt64
  rewrites : Array UInt64

private def decodeInstruction (word : UInt64) : Instruction :=
  if word == 1 then .beginBlock
  else if 8 ≤ word && word < 16 then
    .direct (word &&& 1 != 0) (word &&& 2 != 0) (word &&& 4 != 0)
  else if word == 17 then .virtual true
  else .other

private def encodeComposer : ComposerSource → UInt8
  | .injected => 1
  | .explicit => 2
  | .null => 3

private def encodeRewrite : Rewrite → UInt64
  | .keep => 0
  | .appendArguments => 1
  | .copyComposer => 2
  | .drop => 3

-- @describe word
def run (input : Input) : Result :=
  let planned := plan (input.instructions.map decodeInstruction) input.hasInjected input.hasExplicit
  match planned.preamble with
  | none => ⟨0, 0, #[]⟩
  | some preamble =>
    ⟨encodeComposer preamble.composer, preamble.index.toUInt64, planned.rewrites.map encodeRewrite⟩

end ParserProofs.Runtime.ComposeLoweringPlan
