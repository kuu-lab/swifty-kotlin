namespace ParserProofs.Runtime.DataClassArrayMemberPlan

inductive Route where
  | fallback
  | contentExtension
  | annotationArray
  deriving DecidableEq, Repr

structure Input where
  candidateReceiverClassSymbols : Array UInt64
  arrayClassSymbol : UInt64
  isArrayLike : UInt8
  isAnnotationClass : UInt8

structure Result where
  route : UInt8
  candidateIndex : UInt64

private def Route.tag : Route → UInt8
  | .fallback => 0
  | .contentExtension => 1
  | .annotationArray => 2

private def firstMatchingCandidateIndex (arrayClassSymbol : UInt64) : List UInt64 → Option Nat
  | [] => none
  | candidate :: rest =>
      if candidate == arrayClassSymbol then some 0
      else (firstMatchingCandidateIndex arrayClassSymbol rest).map Nat.succ

private def selectedCandidateIndex (input : Input) : UInt64 :=
  match firstMatchingCandidateIndex input.arrayClassSymbol input.candidateReceiverClassSymbols.toList with
  | some index => index.toUInt64
  | none => 0xffffffffffffffff

-- @describe word
def run (input : Input) : Result :=
  if input.isArrayLike == 0 then
    ⟨Route.fallback.tag, 0xffffffffffffffff⟩
  else if input.isAnnotationClass != 0 then
    ⟨Route.annotationArray.tag, 0xffffffffffffffff⟩
  else
    let index := selectedCandidateIndex input
    if index == 0xffffffffffffffff then ⟨Route.fallback.tag, index⟩
    else ⟨Route.contentExtension.tag, index⟩

theorem annotationArrayPrecedesExtensions (arrayClassSymbol : UInt64)
    (candidates : Array UInt64) :
    (run ⟨candidates, arrayClassSymbol, 1, 1⟩).route = Route.annotationArray.tag := by
  rfl

theorem firstExactReceiverSelectsContentExtension (arrayClassSymbol : UInt64)
    (otherClassSymbol : UInt64) (different : otherClassSymbol ≠ arrayClassSymbol) :
    let input : Input := ⟨#[otherClassSymbol, arrayClassSymbol], arrayClassSymbol, 1, 0⟩
    (run input).route = Route.contentExtension.tag ∧ (run input).candidateIndex = 1 := by
  simp [run, selectedCandidateIndex, firstMatchingCandidateIndex, different]

theorem missingExactReceiverFallsBack (arrayClassSymbol : UInt64)
    (otherClassSymbol : UInt64) (different : otherClassSymbol ≠ arrayClassSymbol) :
    let input : Input := ⟨#[otherClassSymbol], arrayClassSymbol, 1, 0⟩
    (run input).route = Route.fallback.tag ∧ (run input).candidateIndex = 0xffffffffffffffff := by
  simp [run, selectedCandidateIndex, firstMatchingCandidateIndex, different]

theorem nonArrayFallsBackEvenWithMatchingExtension (arrayClassSymbol : UInt64) :
    let input : Input := ⟨#[arrayClassSymbol], arrayClassSymbol, 0, 0⟩
    (run input).route = Route.fallback.tag ∧ (run input).candidateIndex = 0xffffffffffffffff := by
  simp [run]

end ParserProofs.Runtime.DataClassArrayMemberPlan
