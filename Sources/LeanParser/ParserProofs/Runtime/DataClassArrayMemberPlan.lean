namespace ParserProofs.Runtime.DataClassArrayMemberPlan

inductive Route where
  | fallback
  | contentExtension
  | annotationArray
  deriving DecidableEq, Repr

structure Input where
  candidateReceiverClassSymbols : Array UInt64
  arrayClassSymbol : UInt64
  isArrayLike : Bool
  isAnnotationClass : Bool

structure Result where
  route : Route
  candidateIndex : Option UInt64

private def firstMatchingCandidateIndex (arrayClassSymbol : UInt64) : List UInt64 → Option Nat
  | [] => none
  | candidate :: rest =>
      if candidate == arrayClassSymbol then some 0
      else (firstMatchingCandidateIndex arrayClassSymbol rest).map Nat.succ

private def selectedCandidateIndex (input : Input) : Option UInt64 :=
  (firstMatchingCandidateIndex input.arrayClassSymbol input.candidateReceiverClassSymbols.toList).map Nat.toUInt64

-- @describe word
def run (input : Input) : Result :=
  if !input.isArrayLike then
    ⟨.fallback, none⟩
  else if input.isAnnotationClass then
    ⟨.annotationArray, none⟩
  else
    match selectedCandidateIndex input with
    | none => ⟨.fallback, none⟩
    | some index => ⟨.contentExtension, some index⟩

theorem annotationArrayPrecedesExtensions (arrayClassSymbol : UInt64)
    (candidates : Array UInt64) :
    (run ⟨candidates, arrayClassSymbol, true, true⟩).route = .annotationArray := by
  rfl

theorem firstExactReceiverSelectsContentExtension (arrayClassSymbol : UInt64)
    (otherClassSymbol : UInt64) (different : otherClassSymbol ≠ arrayClassSymbol) :
    let input : Input := ⟨#[otherClassSymbol, arrayClassSymbol], arrayClassSymbol, true, false⟩
    (run input).route = .contentExtension ∧ (run input).candidateIndex = some 1 := by
  simp [run, selectedCandidateIndex, firstMatchingCandidateIndex, different]

theorem missingExactReceiverFallsBack (arrayClassSymbol : UInt64)
    (otherClassSymbol : UInt64) (different : otherClassSymbol ≠ arrayClassSymbol) :
    let input : Input := ⟨#[otherClassSymbol], arrayClassSymbol, true, false⟩
    (run input).route = .fallback ∧ (run input).candidateIndex = none := by
  simp [run, selectedCandidateIndex, firstMatchingCandidateIndex, different]

theorem nonArrayFallsBackEvenWithMatchingExtension (arrayClassSymbol : UInt64) :
    let input : Input := ⟨#[arrayClassSymbol], arrayClassSymbol, false, false⟩
    (run input).route = .fallback ∧ (run input).candidateIndex = none := by
  simp [run]

end ParserProofs.Runtime.DataClassArrayMemberPlan
