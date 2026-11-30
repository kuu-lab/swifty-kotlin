set_option warningAsError true

namespace SymbolRecognition

structure Candidate where
  symbolCode : Nat
  spelling : List UInt8
  deriving DecidableEq, Repr

structure Recognition where
  symbolCode : Nat
  consumed : Nat
  deriving DecidableEq, Repr

def candidate (symbolCode : Nat) (spelling : List UInt8) : Candidate :=
  ⟨symbolCode, spelling⟩

def genericCandidates : List Candidate := [
  candidate 13 [0x3D, 0x3D, 0x3D],
  candidate 14 [0x21, 0x3D, 0x3D],
  candidate 26 [0x2E, 0x2E, 0x3C],
  candidate 5 [0x2B, 0x2B],
  candidate 6 [0x2D, 0x2D],
  candidate 8 [0x26, 0x26],
  candidate 9 [0x7C, 0x7C],
  candidate 11 [0x3D, 0x3D],
  candidate 12 [0x21, 0x3D],
  candidate 16 [0x3C, 0x3D],
  candidate 18 [0x3E, 0x3D],
  candidate 20 [0x2B, 0x3D],
  candidate 21 [0x2D, 0x3D],
  candidate 22 [0x2A, 0x3D],
  candidate 23 [0x2F, 0x3D],
  candidate 24 [0x25, 0x3D],
  candidate 25 [0x2E, 0x2E],
  candidate 27 [0x3F, 0x3F],
  candidate 29 [0x3F, 0x2E],
  candidate 30 [0x3F, 0x3A],
  candidate 31 [0x21, 0x21],
  candidate 32 [0x3A, 0x3A],
  candidate 37 [0x2D, 0x3E],
  candidate 38 [0x3D, 0x3E],
  candidate 0 [0x2B],
  candidate 1 [0x2D],
  candidate 2 [0x2A],
  candidate 3 [0x2F],
  candidate 4 [0x25],
  candidate 7 [0x26],
  candidate 10 [0x21],
  candidate 15 [0x3C],
  candidate 17 [0x3E],
  candidate 19 [0x3D],
  candidate 28 [0x3F],
  candidate 33 [0x2C],
  candidate 34 [0x2E],
  candidate 35 [0x3B],
  candidate 36 [0x3A],
  candidate 39 [0x28],
  candidate 40 [0x29],
  candidate 41 [0x5B],
  candidate 42 [0x5D],
  candidate 43 [0x7B],
  candidate 44 [0x7D],
  candidate 45 [0x40],
  candidate 46 [0x23]
]

def Candidate.matches (candidate : Candidate) (input : List UInt8) : Bool :=
  candidate.spelling.isPrefixOf input

def firstMatch (input : List UInt8) : List Candidate → Option Candidate
  | [] => none
  | head :: tail => if head.matches input then some head else firstMatch input tail

def Ordered : List Candidate → Prop
  | [] => True
  | head :: tail =>
      tail.all (fun candidate => decide (candidate.spelling.length ≤ head.spelling.length)) = true ∧
        Ordered tail

theorem genericCandidatesOrdered : Ordered genericCandidates := by
  simp [Ordered, genericCandidates, candidate]

theorem orderedBoundsTail {head : Candidate} {tail : List Candidate}
    (ordered : Ordered (head :: tail)) (candidate : Candidate) (member : candidate ∈ tail) :
    candidate.spelling.length ≤ head.spelling.length := by
  have bound := (List.all_eq_true.mp ordered.1) candidate member
  exact of_decide_eq_true bound

theorem firstMatchIsLongest (input : List UInt8) :
    ∀ (candidates : List Candidate) (chosen : Candidate),
      Ordered candidates →
      firstMatch input candidates = some chosen →
      ∀ candidate, candidate ∈ candidates →
        Candidate.matches candidate input = true →
          candidate.spelling.length ≤ chosen.spelling.length := by
  intro candidates
  induction candidates with
  | nil =>
    intro chosen _ matched candidate member _
    simp [firstMatch] at matched
  | cons head tail ih =>
    intro chosen ordered matched candidate member candidateMatches
    cases headMatches : Candidate.matches head input with
    | false =>
      have tailMatched : firstMatch input tail = some chosen := by
        simpa [firstMatch, headMatches] using matched
      simp only [List.mem_cons] at member
      rcases member with same | member
      · subst candidate
        simp [headMatches] at candidateMatches
      · exact ih chosen ordered.2 tailMatched candidate member candidateMatches
    | true =>
      have chosenIsHead : chosen = head := by
        simpa [firstMatch, headMatches] using matched.symm
      subst chosen
      simp only [List.mem_cons] at member
      rcases member with same | member
      · subst candidate
        exact Nat.le_refl _
      · exact orderedBoundsTail ordered candidate member

def recognizeGeneric (input : List UInt8) : Option Recognition :=
  (firstMatch input genericCandidates).map fun matched =>
    ⟨matched.symbolCode, matched.spelling.length⟩

theorem genericRecognitionIsLongest (input : List UInt8) (chosen : Recognition)
    (recognized : recognizeGeneric input = some chosen) :
    ∀ candidate, candidate ∈ genericCandidates →
      Candidate.matches candidate input = true →
        candidate.spelling.length ≤ chosen.consumed := by
  unfold recognizeGeneric at recognized
  cases matched : firstMatch input genericCandidates with
  | none =>
    simp [matched] at recognized
  | some selected =>
    simp [matched] at recognized
    have chosenIsSelected : chosen = ⟨selected.symbolCode, selected.spelling.length⟩ := by
      exact recognized.symm
    subst chosen
    exact firstMatchIsLongest input genericCandidates selected genericCandidatesOrdered
      matched

def isIdentifierContinue (byte : UInt8) : Bool :=
  let value := byte.toNat
  value == 0x5F ||
    decide (0x41 ≤ value ∧ value ≤ 0x5A) ||
    decide (0x61 ≤ value ∧ value ≤ 0x7A) ||
    decide (0x30 ≤ value ∧ value ≤ 0x39) ||
    decide (0x80 ≤ value)

def identifierBoundary : List UInt8 → Bool
  | [] => true
  | next :: _ => !isIdentifierContinue next

def specialBangBang (input : List UInt8) : Bool :=
  match input with
  | first :: second :: third :: fourth :: rest =>
      first == 0x21 && second == 0x21 && third == 0x69 &&
        (fourth == 0x73 || fourth == 0x6E) && identifierBoundary rest
  | _ => false

def specialQuestionDoubleColon (input : List UInt8) : Bool :=
  match input with
  | first :: second :: third :: _ =>
      first == 0x3F && second == 0x3A && third == 0x3A
  | _ => false

def recognize (input : List UInt8) : Option Recognition :=
  if specialBangBang input then some ⟨10, 1⟩
  else if specialQuestionDoubleColon input then some ⟨28, 1⟩
  else recognizeGeneric input

def recognitionWidth : Option Recognition → Nat
  | none => 0
  | some result => result.consumed

theorem doubleBangIsPriorityForIs (suffix : List UInt8)
    (boundary : identifierBoundary suffix = true) :
    recognize ([0x21, 0x21, 0x69, 0x73] ++ suffix) = some ⟨10, 1⟩ := by
  simp [recognize, specialBangBang, boundary, specialQuestionDoubleColon]

theorem doubleBangIsPriorityForIn (suffix : List UInt8)
    (boundary : identifierBoundary suffix = true) :
    recognize ([0x21, 0x21, 0x69, 0x6E] ++ suffix) = some ⟨10, 1⟩ := by
  simp [recognize, specialBangBang, boundary, specialQuestionDoubleColon]

theorem questionDoubleColonIsPriority (suffix : List UInt8) :
    recognize ([0x3F, 0x3A, 0x3A] ++ suffix) = some ⟨28, 1⟩ := by
  cases suffix <;> simp [recognize, specialBangBang, specialQuestionDoubleColon]

theorem firstMatchNoneOfNoMatch (input : List UInt8) :
    ∀ candidates : List Candidate,
      (∀ candidate, candidate ∈ candidates → Candidate.matches candidate input = false) →
        firstMatch input candidates = none := by
  intro candidates
  induction candidates with
  | nil =>
    intro _
    rfl
  | cons head tail ih =>
    intro noMatches
    have headMisses : Candidate.matches head input = false := noMatches head (by simp)
    have tailMisses : ∀ candidate, candidate ∈ tail → Candidate.matches candidate input = false := by
      intro candidate member
      exact noMatches candidate (by simp [member])
    simp [firstMatch, headMisses, ih tailMisses]

theorem genericMismatchConsumesNothing (input : List UInt8)
    (noMatches : ∀ candidate, candidate ∈ genericCandidates →
      Candidate.matches candidate input = false) :
    recognitionWidth (recognizeGeneric input) = 0 := by
  have noRecognition : recognizeGeneric input = none := by
    unfold recognizeGeneric
    simp [firstMatchNoneOfNoMatch input genericCandidates noMatches]
  simp [noRecognition, recognitionWidth]

theorem mismatchConsumesNothing (input : List UInt8)
    (noBangBang : specialBangBang input = false)
    (noQuestionDoubleColon : specialQuestionDoubleColon input = false)
    (noMatches : ∀ candidate, candidate ∈ genericCandidates →
      Candidate.matches candidate input = false) :
    recognitionWidth (recognize input) = 0 := by
  simp only [recognize, noBangBang, noQuestionDoubleColon, ↓reduceIte]
  exact genericMismatchConsumesNothing input noMatches

end SymbolRecognition
