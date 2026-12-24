import ParserProofs.TestInheritance

/-
Record-shaped test-inheritance application for the generated scan binding.
Methods are flat 4-word records; the declaration and bit masks ride as fixed
parameters. Output: kept/annotations fixed, removal IDs in the trailing array.
-/

namespace ParserProofs.Runtime.TestInheritance

open ParserProofs

structure Input where
  methods : Array UInt64
  declNameId : UInt64
  declOverride : Bool
  declParamsEmpty : Bool
  declReceiverNil : Bool
  declContextEmpty : Bool
  declTags : UInt64
  testBit : UInt64
  ignoreBit : UInt64
  lifecycleMask : UInt64

structure Result where
  kept : Bool
  annotations : UInt64
  removeIds : Array UInt64

private def decodeMethods (words : Array UInt64) : List TIMethod :=
  let count := words.size / 4
  (List.range count).map fun i =>
    let base := i * 4
    ⟨words[base]!.toNat, words[base + 1]!.toNat, words[base + 2]! != 0, words[base + 3]!.toNat⟩

-- @describe word ParserProofs.Runtime.TestInheritance.run
def run (input : Input) : Result :=
  let decl : TIDecl := ⟨
    input.declNameId.toNat, input.declOverride, input.declParamsEmpty,
    input.declReceiverNil, input.declContextEmpty, input.declTags.toNat⟩
  let outcome := tiApply (decodeMethods input.methods) decl
    input.testBit.toNat input.ignoreBit.toNat input.lifecycleMask.toNat
  ⟨outcome.kept, UInt64.ofNat outcome.annotations,
    (outcome.removeIds.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.TestInheritance

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.TestRunnerMethodValidation

structure Input where
  hasParameters : Bool
  hasExtensionReceiver : Bool
  hasContextReceivers : Bool
  isGeneric : Bool
  isSuspend : Bool
  returnsUnit : Bool

structure Result where
  reject : Bool

-- @describe word ParserProofs.Runtime.TestRunnerMethodValidation.run
def run (input : Input) : Result :=
  ⟨input.hasParameters || input.hasExtensionReceiver || input.hasContextReceivers ||
    input.isGeneric || input.isSuspend || !input.returnsUnit⟩

theorem acceptsExactlySupportedMethods (input : Input) :
    (run input).reject = false ↔
      input.hasParameters = false ∧ input.hasExtensionReceiver = false ∧
      input.hasContextReceivers = false ∧ input.isGeneric = false ∧
      input.isSuspend = false ∧ input.returnsUnit = true := by
  simp [run, Bool.or_eq_false_iff, and_assoc]

end ParserProofs.Runtime.TestRunnerMethodValidation
end

section
namespace ParserProofs.Runtime.TestRunnerSuiteValidation

structure Input where
  facts : ByteArray
  ownerCount : UInt64
  isObject : Bool
  isGeneric : Bool
  isInner : Bool

structure Result where
  diagnostics : Array UInt64

inductive Diagnostic where
  | inaccessibleOrUnsupported
  | noCallableConstructor

def Diagnostic.code : Diagnostic → UInt64
  | .inaccessibleOrUnsupported => 1
  | .noCallableConstructor => 2

/- Constructor parameters carry default and vararg in bits 0 and 1.
   A constructor ends with bit 2 set, plus accessibility and signature presence in bits 0 and 1. -/
def hasUsableConstructor : List UInt8 → Bool → Bool
  | [], _ => false
  | flags :: rest, omittable =>
    if flags < 4 then
      hasUsableConstructor rest (omittable && (flags != 0))
    else
      (flags == 7 && omittable) || hasUsableConstructor rest true

theorem scanParameters (parameters rest : List UInt8) (omittable : Bool)
    (parameterFlags : ∀ flag ∈ parameters, flag < 4) :
    hasUsableConstructor (parameters ++ rest) omittable =
      hasUsableConstructor rest (omittable && parameters.all (· != 0)) := by
  induction parameters generalizing omittable with
  | nil => simp
  | cons flags more ih =>
    have isParameter := parameterFlags flags (by simp)
    have remaining : ∀ flag ∈ more, flag < 4 := by
      intro flag member
      exact parameterFlags flag (by simp [member])
    simp [hasUsableConstructor, isParameter, ih _ remaining, Bool.and_assoc]

theorem scanConstructor (parameters rest : List UInt8) (footer : UInt8)
    (parameterFlags : ∀ flag ∈ parameters, flag < 4) (isFooter : ¬ footer < 4) :
    hasUsableConstructor (parameters ++ footer :: rest) true =
      (((footer == 7) && parameters.all (· != 0)) || hasUsableConstructor rest true) := by
  rw [scanParameters parameters (footer :: rest) true parameterFlags]
  simp [hasUsableConstructor, isFooter]

def diagnostics (ownersAccessible isObject isGeneric isInner hasConstructor : Bool) : List Diagnostic :=
  (if !ownersAccessible || isGeneric || isInner then [.inaccessibleOrUnsupported] else []) ++
    (if !isObject && !hasConstructor then [.noCallableConstructor] else [])

-- @describe word ParserProofs.Runtime.TestRunnerSuiteValidation.run
def run (input : Input) : Result :=
  let facts := input.facts.toList
  let owners := facts.take input.ownerCount.toNat
  let constructors := facts.drop input.ownerCount.toNat
  ⟨(diagnostics (owners.all (· == 1)) input.isObject input.isGeneric input.isInner
    (input.isObject || hasUsableConstructor constructors true)).toArray.map Diagnostic.code⟩

theorem objectDiagnostics (accessible generic inner hasConstructor : Bool) :
    diagnostics accessible true generic inner hasConstructor =
      if !accessible || generic || inner then [.inaccessibleOrUnsupported] else [] := by
  simp [diagnostics]

theorem invalidClassDiagnosticsInOrder (accessible generic inner : Bool)
    (unsupported : (!accessible || generic || inner) = true) :
    diagnostics accessible false generic inner false =
      [.inaccessibleOrUnsupported, .noCallableConstructor] := by
  simp [diagnostics, unsupported]

end ParserProofs.Runtime.TestRunnerSuiteValidation
end
