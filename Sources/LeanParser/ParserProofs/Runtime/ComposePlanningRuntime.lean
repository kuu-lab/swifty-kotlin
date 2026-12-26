import ParserProofs.AndroidDIPlugins
import ParserProofs.ComposePlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.ComposeMemberABI

structure Input where
  sourceParamCount : UInt64
  valueParamCount : UInt64
  maskCount : UInt64
  hasDefault : Bool
  isStatic : Bool
  isSuspend : Bool
  hasAnnotation : Bool
  hasComposer : Bool
  masksAreInt : Bool

structure Result where
  valid : Bool

-- @describe scalar ParserProofs.Runtime.ComposeMemberABI.run
def run (input : Input) : Result :=
  ⟨ParserProofs.composeMemberABI input.sourceParamCount.toNat input.valueParamCount.toNat
    input.maskCount.toNat input.hasDefault input.isStatic input.isSuspend
    input.hasAnnotation input.hasComposer input.masksAreInt⟩

end ParserProofs.Runtime.ComposeMemberABI
end

section
section

/- Original module: ComposableContext. -/

/-
Array-backed composable-context input for the generated typed word binding.
Each lambda word carries the bit layout defined in ParserProofs.ComposableContext.
-/

namespace ParserProofs.Runtime.ComposableContext

structure ScanInput where
  lambdaFacts : Array UInt64
  hasFunction : Bool
  isComposable : Bool
  isReadOnly : Bool
  isSuppressed : Bool

structure ScanResult where
  allowed : Bool
  isReadOnly : Bool

-- @describe word ParserProofs.Runtime.ComposableContext.run
def run (input : ScanInput) : ScanResult :=
  let state := ParserProofs.ComposableContext.evaluate
    input.lambdaFacts input.hasFunction input.isComposable input.isReadOnly input.isSuppressed
  ⟨state.allowed, state.isReadOnly⟩

end ParserProofs.Runtime.ComposableContext

end

section

/- Original module: ComposeLoweringPlan. -/

namespace ParserProofs.Runtime.ComposeLoweringPlan
open ParserProofs.ComposeLoweringPlan

structure Input where
  instructions : Array UInt64
  hasInjected : Bool
  hasExplicit : Bool

structure Result where
  composer : Option ComposerSource
  preambleIndex : UInt64
  rewrites : Array UInt64

private def decodeInstruction (word : UInt64) : Instruction :=
  if word == 1 then .beginBlock
  else if 8 ≤ word && word < 16 then
    .direct (word &&& 1 != 0) (word &&& 2 != 0) (word &&& 4 != 0)
  else if word == 17 then .virtual true
  else .other

private def encodeRewrite : Rewrite → UInt64
  | .keep => 0
  | .appendArguments => 1
  | .copyComposer => 2
  | .drop => 3

-- @describe word ParserProofs.Runtime.ComposeLoweringPlan.run
def run (input : Input) : Result :=
  let planned := plan (input.instructions.map decodeInstruction) input.hasInjected input.hasExplicit
  match planned.preamble with
  | none => ⟨none, 0, #[]⟩
  | some preamble =>
    ⟨some preamble.composer, preamble.index.toUInt64, planned.rewrites.map encodeRewrite⟩

end ParserProofs.Runtime.ComposeLoweringPlan

end
end
