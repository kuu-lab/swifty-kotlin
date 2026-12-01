import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

structure CallArgumentPrefix where
  label : Option Nat
  isSpread : Bool
  expressionStart : Nat
  deriving DecidableEq

def scanCallArgumentPrefix (input : Input) (start : Nat) : CallArgumentPrefix :=
  let named := (input.get start).identifierLike && ((input.get (start + 1)).kind == .assign)
  let afterLabel := if named then start + 2 else start
  let isSpread := (input.get afterLabel).kind == .star
  ⟨if named then some start else none, isSpread, if isSpread then afterLabel + 1 else afterLabel⟩

theorem callArgumentLabelIff :
    (scanCallArgumentPrefix input start).label = some start ↔
      (input.get start).identifierLike = true ∧ (input.get (start + 1)).kind = .assign := by
  simp [scanCallArgumentPrefix]

theorem callArgumentNamedPrefix (eligible : (input.get start).identifierLike = true)
    (assign : (input.get (start + 1)).kind = .assign)
    (ordinary : (input.get (start + 2)).kind ≠ .star) :
    scanCallArgumentPrefix input start = ⟨some start, false, start + 2⟩ := by
  simp [scanCallArgumentPrefix, eligible, assign, ordinary]

theorem callArgumentSpreadPrefix (star : (input.get start).kind = .star)
    (notLabel : (input.get start).identifierLike = false) :
    scanCallArgumentPrefix input start = ⟨none, true, start + 1⟩ := by
  simp [scanCallArgumentPrefix, star, notLabel]

theorem callArgumentNamedSpreadPrefix (eligible : (input.get start).identifierLike = true)
    (assign : (input.get (start + 1)).kind = .assign)
    (star : (input.get (start + 2)).kind = .star) :
    scanCallArgumentPrefix input start = ⟨some start, true, start + 3⟩ := by
  simp [scanCallArgumentPrefix, eligible, assign, star]

theorem callArgumentWithoutPrefix (notStar : (input.get start).kind ≠ .star)
    (unnamed : (input.get start).identifierLike = false ∨ (input.get (start + 1)).kind ≠ .assign) :
    scanCallArgumentPrefix input start = ⟨none, false, start⟩ := by
  rcases unnamed with notLabel | notAssign
  · simp [scanCallArgumentPrefix, notStar, notLabel]
  · simp [scanCallArgumentPrefix, notStar, notAssign]

end TypeArguments.FFI
