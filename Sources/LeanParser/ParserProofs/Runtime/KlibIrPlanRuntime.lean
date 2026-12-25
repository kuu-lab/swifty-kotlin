import ParserProofs.KlibIr

set_option warningAsError true

section

/- Original module: KlibCallArgumentPlan. -/

namespace ParserProofs.Runtime.KlibCallArgumentPlan

open ParserProofs.KlibCallArguments

structure ScanInput where
  words : Array UInt64
  currentCount : UInt64
  pre240Count : UInt64
  legacyCount : UInt64

structure ScanResult where
  representation : UInt64
  receiverCount : UInt64
  actions : Array UInt64

private def actionCode : ValueAction → UInt64
  | .supplied => 0
  | .useDefault => 1
  | .emptyVararg => 2
  | .missingParameter => 3
  | .missingRequired => 4

-- @describe word ParserProofs.Runtime.KlibCallArgumentPlan.run
def run (input : ScanInput) : ScanResult := Id.run do
  let currentCount := input.currentCount.toNat
  let pre240Count := input.pre240Count.toNat
  let legacyStart := currentCount + pre240Count
  let parameterStart := legacyStart + input.legacyCount.toNat
  if input.legacyCount < 2 || input.words.size < parameterStart then
    return ⟨3, 0, #[]⟩
  let plan := layout currentCount pre240Count (input.words.size - parameterStart)
  let (representation, start, stop) : UInt64 × Nat × Nat := match plan.representation with
    | .current => (0, 0, currentCount)
    | .pre240 => (1, currentCount, legacyStart)
    | .legacy => (2, legacyStart, parameterStart)
  let valueStart := start + plan.receiverCount
  let mut actions := #[]
  for index in [valueStart:stop] do
    let present := input.words.getD index 0 != 0
    let parameter := input.words[parameterStart + (index - valueStart)]?
    let flags := parameter.map fun word => (word &&& 1 != 0, word &&& 2 != 0)
    actions := actions.push (actionCode (valueAction present flags))
  return ⟨representation, plan.receiverCount.toUInt64, actions⟩

end ParserProofs.Runtime.KlibCallArgumentPlan

end

section

/- Original module: KlibComponentSelection. -/

namespace ParserProofs.Runtime.KlibComponentSelection

structure Input where
  flags : ByteArray

structure Result where
  index : Option Nat

-- @describe word ParserProofs.Runtime.KlibComponentSelection.run
def run (input : Input) : Result :=
  ⟨ParserProofs.KlibComponentSelection.select input.flags.data⟩

end ParserProofs.Runtime.KlibComponentSelection

end

section

/- Original module: KlibFinallyCleanup. -/

namespace ParserProofs.Runtime.KlibFinallyCleanup

structure Input where
  handlerDepths : Array UInt64
  destinationDepth : Nat

structure Result where
  steps : Array UInt64

-- @describe word ParserProofs.Runtime.KlibFinallyCleanup.run
def run (input : Input) : Result :=
  let plan := KlibFinallyPlan.plan (input.handlerDepths.toList.map UInt64.toNat) input.destinationDepth
  ⟨(plan.flatMap fun step =>
    [UInt64.ofNat step.stackIndex, UInt64.ofNat step.skipping,
      (step.outerHandlerIndex.map UInt64.ofNat).getD (UInt64.ofNat (UInt64.size - 1))]).toArray⟩

end ParserProofs.Runtime.KlibFinallyCleanup

end
