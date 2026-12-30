import ParserProofs.Runtime.LeanBatch
import SemaProofs.SemaExpectActual

set_option warningAsError true


-- Original module: ParserProofs.Runtime.AbstractActualMemberFlags


namespace ParserProofs.Runtime.AbstractActualMemberFlagsFFI

open AbstractActualMemberFlags

private def Query.code : AbstractActualMemberFlags.Query → UInt8
  | .expectCount => 0
  | .actualCount => 1
  | .expectDeclaration => 2
  | .expectHasSignature => 3
  | .expectName => 4
  | .actualName => 5
  | .actualDeclaration => 6
  | .signaturesMatch => 7
  | .inheritAbstract => 8

@[extern "kswiftk_lean_query_abstract_actual_member_flags"]
opaque query (context : USize) (stage : UInt8) (expected actual : USize) : IO USize

-- @describe borrowedQueryScan ParserProofs.Runtime.AbstractActualMemberFlagsFFI.run ParserProofs.Runtime.AbstractActualMemberFlagsFFI.query
@[export kswiftk_lean_inherit_abstract_actual_member_flags]
def run (context : USize) (expectClass actualClass expectAbstract actualAbstract : UInt8) : IO Unit :=
  inheritFlags (fun stage expected actual => do
    return (← query context (Query.code stage) expected.toUSize actual.toUSize).toNat)
    (expectClass != 0) (actualClass != 0) (expectAbstract != 0) (actualAbstract != 0)

end ParserProofs.Runtime.AbstractActualMemberFlagsFFI

-- Original module: ParserProofs.Runtime.ExpectActualFunctionSignature


namespace ParserProofs.Runtime.ExpectActualFunctionSignatureFFI

open ExpectActualFunctionSignature

private def Check.code : ExpectActualFunctionSignature.Check → UInt8
  | .parameterCount => 0
  | .suspend => 1
  | .vararg => 2
  | .reified => 3
  | .classTypeParameterCount => 4
  | .ownerTypeParameters => 5
  | .bindTypeParameter => 6
  | .firstUpperBounds => 7
  | .allUpperBounds => 8
  | .receiver => 9
  | .parameters => 10
  | .returnType => 11

@[extern "kswiftk_lean_query_expect_actual_function_signature"]
opaque query (context : USize) (stage : UInt8) (index : USize) : IO UInt8

-- @describe borrowedQueryScan ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.run ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.query
@[export kswiftk_lean_match_expect_actual_function_signature]
def run (context expectCount actualCount : USize) (deferReturnType : UInt8) : IO UInt8 := do
  let result ← matchSignature (fun stage index => do
    return (← query context (Check.code stage) index.toUSize) != 0)
    expectCount.toNat actualCount.toNat (deferReturnType != 0)
  return if result then 1 else 0

end ParserProofs.Runtime.ExpectActualFunctionSignatureFFI

-- Original module: ParserProofs.Runtime.ExpectActualInferenceDeferral

namespace ParserProofs.Runtime.ExpectActualInferenceDeferral

structure Input where
  kind : UInt8
  headerType : UInt32
  nullableAnyType : UInt32
  anyType : UInt32
  hasDeclaration : Bool
  hasExplicitType : Bool
  hasExpressionBody : Bool

structure Result where
  shouldDefer : Bool

-- @describe scalar ParserProofs.Runtime.ExpectActualInferenceDeferral.run
def run (input : Input) : Result :=
  let untyped := input.hasDeclaration && !input.hasExplicitType
  ⟨untyped &&
    ((input.kind == 1 && input.headerType == input.nullableAnyType) ||
     (input.kind == 2 && input.headerType == input.anyType && input.hasExpressionBody))⟩

theorem property_iff (header nullableAny any : UInt32) (found explicit expr : Bool) :
    (run ⟨1, header, nullableAny, any, found, explicit, expr⟩).shouldDefer = true ↔
      found = true ∧ explicit = false ∧ header = nullableAny := by
  cases found <;> cases explicit <;> simp [run]

theorem callable_iff (header nullableAny any : UInt32) (found explicit expr : Bool) :
    (run ⟨2, header, nullableAny, any, found, explicit, expr⟩).shouldDefer = true ↔
      found = true ∧ explicit = false ∧ header = any ∧ expr = true := by
  cases found <;> cases explicit <;> cases expr <;> simp [run]

theorem unrelated_kind_never_defers (input : Input) (property : input.kind ≠ 1)
    (callable : input.kind ≠ 2) : (run input).shouldDefer = false := by
  simp [run, property, callable]

end ParserProofs.Runtime.ExpectActualInferenceDeferral

-- Original module: ParserProofs.Runtime.ExpectActualMatchingFFI


namespace ParserProofs.Runtime.ExpectActualOrder

open ParserProofs.ExpectActualMatching

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  indices : Array UInt64

-- @describe word ParserProofs.Runtime.ExpectActualOrder.run
def run (input : Input) : Result := Id.run do
  if input.words.size % 2 != 0 then return ⟨false, #[]⟩
  let mut expects := #[]
  for index in [:input.words.size / 2] do
    let depth := input.words[2 * index]!
    let id := input.words[2 * index + 1]!
    expects := expects.push (⟨depth.toNat, id.toNat⟩, index)
  return ⟨true, (orderExpects expects.toList).map (fun (_, index) => UInt64.ofNat index) |>.toArray⟩

end ParserProofs.Runtime.ExpectActualOrder

namespace ParserProofs.Runtime.ExpectActualCandidatePlan

open ParserProofs.ExpectActualMatching

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  hasDirectActual : Bool
  indices : Array UInt64

private def flag (flags : UInt64) (index : Nat) : Bool :=
  (flags >>> UInt64.ofNat index) &&& 1 != 0

-- @describe word ParserProofs.Runtime.ExpectActualCandidatePlan.run
def run (input : Input) : Result := Id.run do
  let words := input.words
  let invalid : Result := ⟨false, false, #[]⟩
  if words.size < 2 || words.size % 2 != 0 then return invalid
  let flags := words[0]!
  let directCount := words[1]!.toNat
  let candidateCount := (words.size - 2) / 2
  if directCount > candidateCount then return invalid
  let expect : ExpectKind := ⟨flag flags 0, flag flags 1, flag flags 2⟩
  let mut direct := #[]
  let mut aliases := #[]
  for index in [:candidateCount] do
    let id := words[2 + 2 * index]!
    let flags := words[3 + 2 * index]!
    let candidate : Candidate :=
      ⟨index, id.toNat, flag flags 0, flag flags 1, flag flags 2, flag flags 3⟩
    if index < directCount then
      direct := direct.push candidate
    else
      aliases := aliases.push candidate
  let result := plan expect direct.toList aliases.toList
  return ⟨true, result.hasDirectActual, result.indices.map UInt64.ofNat |>.toArray⟩

end ParserProofs.Runtime.ExpectActualCandidatePlan

namespace ParserProofs.Runtime.ExpectActualMissingDiagnostic

structure Input where
  commonModule : Bool
  hasDirectActual : Bool
  optionalExpectation : Bool

structure Result where
  shouldDiagnose : Bool

-- @describe scalar ParserProofs.Runtime.ExpectActualMissingDiagnostic.run
def run (input : Input) : Result :=
  ⟨ParserProofs.ExpectActualMatching.shouldDiagnoseMissing input.commonModule
    input.hasDirectActual input.optionalExpectation⟩

end ParserProofs.Runtime.ExpectActualMissingDiagnostic

-- Original module: ParserProofs.Runtime.ExpectActualTypeShape


namespace ParserProofs.Runtime.ExpectActualTypeShape

structure Input where
  words : Array UInt64

structure Result where
  matched : Bool

-- @describe word ParserProofs.Runtime.ExpectActualTypeShape.run
def run (input : Input) : Result :=
  ⟨ParserProofs.ExpectActualTypeShape.matchWords input.words⟩

end ParserProofs.Runtime.ExpectActualTypeShape

-- Original module: ParserProofs.Runtime.OrphanActualDiagnostics


namespace ParserProofs.Runtime.OrphanActualDiagnostics

open ParserProofs.OrphanActualDiagnostics

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.OrphanActualDiagnostics.run
def run (input : ScanInput) : ScanResult := Id.run do
  let mut indices := #[]
  for i in [:input.bytes.size] do
    let flags := input.bytes[i]!
    let hasBit (mask : UInt8) := flags &&& mask != 0
    if shouldDiagnose (hasBit 1) (hasBit 2) (hasBit 4) (hasBit 8) then
      indices := indices.push (UInt64.ofNat i)
  return ⟨indices⟩

theorem run_preserves_diagnostic_order :
    (run ⟨⟨#[0, 1, 3, 5, 1, 9, 1]⟩⟩).words = #[1, 4, 6] := by decide +kernel

end ParserProofs.Runtime.OrphanActualDiagnostics
