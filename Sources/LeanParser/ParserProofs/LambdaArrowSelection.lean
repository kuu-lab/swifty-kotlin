import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace ParserProofs.LambdaArrowSelection

open TypeArguments.FFI

structure LambdaArrowDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq

def LambdaArrowDepth.isTopLevel (depth : LambdaArrowDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def LambdaArrowDepth.step (depth : LambdaArrowDepth) (kind : Kind) : LambdaArrowDepth :=
  match kind with
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | _ => depth

def isLambdaArrowCandidate (depth : LambdaArrowDepth) (kind : Kind) : Bool :=
  kind == .arrow && depth.isTopLevel

theorem lambdaArrowCandidateRequiresTopLevel
    (candidate : isLambdaArrowCandidate depth kind = true) :
    kind = .arrow ∧ depth.angle = 0 ∧ depth.paren = 0 ∧ depth.bracket = 0 ∧ depth.brace = 0 := by
  simp [isLambdaArrowCandidate, LambdaArrowDepth.isTopLevel, and_assoc] at candidate
  exact candidate

theorem nestedLambdaArrowIsNotCandidate
    (nested : depth.isTopLevel = false) :
    isLambdaArrowCandidate depth .arrow = false := by
  simp [isLambdaArrowCandidate, nested]

def scanLambdaArrowCandidatesFrom (input : Input) (index : Nat)
    (depth : LambdaArrowDepth) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    let token := input.get index
    if isLambdaArrowCandidate depth token.kind then
      index :: scanLambdaArrowCandidatesFrom input (index + 1) (depth.step token.kind) fuel
    else
      scanLambdaArrowCandidatesFrom input (index + 1) (depth.step token.kind) fuel

def scanLambdaArrowCandidates (input : Input) : List Nat :=
  scanLambdaArrowCandidatesFrom input 0 {} input.count

def selectLastValidCandidate (valid : Nat → Bool) : List Nat → Option Nat
  | [] => none
  | candidate :: rest =>
    match selectLastValidCandidate valid rest with
    | some selected => some selected
    | none => if valid candidate then some candidate else none

def lambdaArrowIndex (input : Input) (valid : Nat → Bool) : Option Nat :=
  selectLastValidCandidate valid (scanLambdaArrowCandidates input)

theorem selectLastValidCandidatePrefersTail
    (tailHit : selectLastValidCandidate valid rest = some selected) :
    selectLastValidCandidate valid (candidate :: rest) = some selected := by
  simp [selectLastValidCandidate, tailHit]

theorem selectLastValidCandidateUsesHeadOnlyAfterTailMisses
    (tailMiss : selectLastValidCandidate valid rest = none) :
    selectLastValidCandidate valid (candidate :: rest) =
      (if valid candidate then some candidate else none) := by
  simp [selectLastValidCandidate, tailMiss]

theorem selectLastValidCandidateNoneMeansNoValidCandidate :
    selectLastValidCandidate valid candidates = none →
      ∀ candidate ∈ candidates, valid candidate = false := by
  induction candidates with
  | nil =>
    intro _ candidate membership
    contradiction
  | cons head tail ih =>
    intro result candidate membership
    unfold selectLastValidCandidate at result
    split at result
    · contradiction
    · rename_i tailMiss
      by_cases headValid : valid head = true
      · simp [headValid] at result
      · simp [headValid] at result
        rcases List.mem_cons.mp membership with equality | tailMembership
        · subst equality
          exact Bool.eq_false_of_ne_true headValid
        · exact ih tailMiss candidate tailMembership

theorem selectLastValidCandidateHitIsValid
    (hit : selectLastValidCandidate valid candidates = some selected) :
    valid selected = true := by
  induction candidates with
  | nil => contradiction
  | cons head tail ih =>
    unfold selectLastValidCandidate at hit
    split at hit
    · rename_i tailHit
      cases hit
      exact ih tailHit
    · rename_i tailMiss
      by_cases headValid : valid head = true
      · simp [headValid] at hit
        cases hit
        exact headValid
      · simp [headValid] at hit

end ParserProofs.LambdaArrowSelection
