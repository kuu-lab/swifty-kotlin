section

/-
Capture-prefix eligibility for closure conversion of ordinary KIR lambdas.
-/
namespace ParserProofs.ClosureLambdaCapturePrefix

structure Candidate where
  lambdaExprID : Int
  parameterSymbols : List UInt64
  callSiteArities : List Nat

private def signedWord (word : UInt64) : Int :=
  let value := word.toNat
  if value < 9223372036854775808 then
    Int.ofNat value
  else
    Int.ofNat value - Int.ofNat 18446744073709551616

private def signedSymbol (word : UInt64) : Int :=
  let value := word.toNat % 4294967296
  if value < 2147483648 then
    Int.ofNat value
  else
    Int.ofNat value - Int.ofNat 4294967296

def captureSymbolThreshold (lambdaExprID : Int) : Int :=
  -1500000 - lambdaExprID * 256

def isCaptureParamSymbol (lambdaExprID : Int) (symbol : UInt64) : Bool :=
  signedSymbol symbol < captureSymbolThreshold lambdaExprID

def capturePrefixCount (lambdaExprID : Int) : List UInt64 → Nat
  | [] => 0
  | symbol :: rest =>
      if isCaptureParamSymbol lambdaExprID symbol then
        1 + capturePrefixCount lambdaExprID rest
      else
        0

theorem capturePrefixCount_le_size (lambdaExprID : Int) (symbols : List UInt64) :
    capturePrefixCount lambdaExprID symbols ≤ symbols.length := by
  induction symbols with
  | nil => simp [capturePrefixCount]
  | cons symbol rest ih =>
      by_cases capture : isCaptureParamSymbol lambdaExprID symbol
      · simp only [capturePrefixCount, capture, ite_true, List.length_cons]
        omega
      · simp [capturePrefixCount, capture]

private def candidateCaptureCount (candidate : Candidate) : Nat :=
  let captureCount := capturePrefixCount candidate.lambdaExprID candidate.parameterSymbols
  let valueParamCount := candidate.parameterSymbols.length - captureCount
  if captureCount > 0 && valueParamCount > 0 && candidate.callSiteArities.contains candidate.parameterSymbols.length then
    captureCount
  else
    0

private def decodeCandidates (words : Array UInt64) : Option (Array Candidate) := Id.run do
  let some countWord := words[0]? | return none
  let count := countWord.toNat
  if count > words.size then return none
  let mut candidates := #[]
  let mut cursor := 1
  for _ in [0:count] do
    if cursor + 3 > words.size then return none
    let lambdaExprID := signedWord (words.getD cursor 0)
    let parameterCount := (words.getD (cursor + 1) 0).toNat
    cursor := cursor + 2
    if parameterCount > words.size - cursor then return none
    let parameterSymbols := (List.range parameterCount).map fun index => words.getD (cursor + index) 0
    cursor := cursor + parameterCount
    if cursor >= words.size then return none
    let arityCount := (words.getD cursor 0).toNat
    cursor := cursor + 1
    if arityCount > words.size - cursor then return none
    let callSiteArities := (List.range arityCount).map fun index => (words.getD (cursor + index) 0).toNat
    cursor := cursor + arityCount
    candidates := candidates.push ⟨lambdaExprID, parameterSymbols, callSiteArities⟩
  if cursor != words.size then return none
  return some candidates

/-- Return a capture count only when the captures form a prefix, the lambda
    has at least one value parameter, and an actual call uses the full KIR
    parameter arity. A zero result means closure conversion must skip it. -/
def plan (words : Array UInt64) : Option (Array UInt64) := do
  let candidates ← decodeCandidates words
  return candidates.map fun candidate => UInt64.ofNat (candidateCaptureCount candidate)

end ParserProofs.ClosureLambdaCapturePrefix

end

section

namespace ParserProofs.LambdaCaptureEligibility

inductive Decision where
  | reject
  | capture
  | sameOwnerReceiver
  | enclosingInnerInstance
  | semanticSymbol
  | reifiedToken
  | contractInitialization
  deriving DecidableEq

inductive SymbolKind where
  | missing
  | ordinary
  | reifiedTypeParameter
  deriving DecidableEq

structure ScopeFacts where
  candidate : UInt32
  ownReceiver : UInt32
  firstParameter : UInt32
  lastParameter : UInt32
  hasLocalValue : Bool
  hasDelegateStorage : Bool
  hasOuterReceiver : Bool
  hasActiveReceiver : Bool

def ScopeFacts.excludes (facts : ScopeFacts) : Bool :=
  facts.candidate == facts.ownReceiver ||
    (facts.lastParameter <= facts.candidate && facts.candidate <= facts.firstParameter)

def ScopeFacts.hasBoundCapture (facts : ScopeFacts) : Bool :=
  facts.hasLocalValue || facts.hasDelegateStorage || facts.hasOuterReceiver || facts.hasActiveReceiver

def fromScope (facts : ScopeFacts) : Decision :=
  if facts.excludes then .reject
  else if facts.hasBoundCapture then .capture
  else .sameOwnerReceiver

def fromSameOwnerReceiver (available : Bool) : Decision :=
  if available then .capture else .enclosingInnerInstance

def fromEnclosingInnerInstance (available : Bool) : Decision :=
  if available then .capture else .semanticSymbol

def fromSemanticSymbol : SymbolKind → Decision
  | .missing => .reject
  | .ordinary => .contractInitialization
  | .reifiedTypeParameter => .reifiedToken

theorem ownSymbolStopsBeforeLookups (facts : ScopeFacts) (h : facts.excludes = true) :
    fromScope facts = .reject := by simp [fromScope, h]

theorem liveBindingStopsBeforeOwnerLookups (facts : ScopeFacts)
    (allowed : facts.excludes = false) (bound : facts.hasBoundCapture = true) :
    fromScope facts = .capture := by simp [fromScope, allowed, bound]

theorem availableReceiverStopsBeforeInnerLookup :
    fromSameOwnerReceiver true = .capture := rfl

theorem enclosingFieldStopsBeforeSemanticLookup :
    fromEnclosingInnerInstance true = .capture := rfl

theorem reifiedSymbolUsesOnlyToken :
    fromSemanticSymbol .reifiedTypeParameter = .reifiedToken := rfl

end ParserProofs.LambdaCaptureEligibility

end
