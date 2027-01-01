import ParserProofs.LambdaTokenScan
import ParserProofs.Runtime.TokenInput

set_option warningAsError true

namespace TypeArguments.FFI

structure LambdaParameterDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq

def LambdaParameterDepth.isTopLevel (depth : LambdaParameterDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def LambdaParameterDepth.step (depth : LambdaParameterDepth) (kind : Kind) : LambdaParameterDepth :=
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

end TypeArguments.FFI

namespace ParserProofs.LambdaArrowSelection

open TypeArguments.FFI

def isLambdaArrowCandidate (depth : LambdaParameterDepth) (kind : Kind) : Bool :=
  kind == .arrow && depth.isTopLevel

theorem lambdaArrowCandidateRequiresTopLevel
    (candidate : isLambdaArrowCandidate depth kind = true) :
    kind = .arrow ∧ depth.angle = 0 ∧ depth.paren = 0 ∧ depth.bracket = 0 ∧ depth.brace = 0 := by
  simp [isLambdaArrowCandidate, LambdaParameterDepth.isTopLevel, and_assoc] at candidate
  exact candidate

theorem nestedLambdaArrowIsNotCandidate
    (nested : depth.isTopLevel = false) :
    isLambdaArrowCandidate depth .arrow = false := by
  simp [isLambdaArrowCandidate, nested]

def scanLambdaArrowCandidatesFrom (input : Input) (index : Nat)
    (depth : LambdaParameterDepth) : Nat → List Nat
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

namespace ParserProofs.LambdaParamSegment

open ParserProofs.LambdaTokenScan

abbrev LPSCls := LambdaTokenScan.Cls
abbrev LPSToken := LambdaTokenScan.Token

/-- Annotation oracle: positions of `@` map to the index after the parsed
    annotation (0 encodes "no annotation parses"). Stays in Swift. -/
structure LPSOracles where
  annotationEnd : List LPSToken → Nat → Option Nat

/-- Scan result: structural validity plus every type range the caller must
    validate with the Swift type parser. Type validity never affects the scan
    structure, so collecting the ranges in one pass is equivalent to the
    original interleaved validation. -/
structure LPSScan where
  structuralValid : Bool
  typeRanges : List (Nat × Nat)
  deriving DecidableEq, Repr

def lpsJoin (a b : LPSScan) : LPSScan :=
  ⟨a.structuralValid && b.structuralValid, a.typeRanges ++ b.typeRanges⟩

def lpsFail : LPSScan := ⟨false, []⟩

mutual
/-- Scan a lambda parameter segment over tokens[start, end): leading
    annotations, a nested destructuring group or a name, then an optional
    colon+type boundary. -/
def lpsScanSegment (tokens : List LPSToken) (oracles : LPSOracles) (fuel : Nat)
    (start endIdx : Nat) : LPSScan :=
  match fuel with
  | 0 => lpsFail
  | step + 1 =>
    let idx := skipAnnotationsGo tokens oracles.annotationEnd endIdx start (endIdx - start + 1)
    if idx >= endIdx then lpsFail
    else
      let tok := tokenAt tokens idx
      let afterName : Option (Nat × LPSScan) :=
        if tok.cls == .lparen || tok.cls == .lbracket then do
          let closeIdx ← closeIndex tokens idx endIdx
          let inner := (tokens.drop (idx + 1)).take (closeIdx - (idx + 1))
          let innerScan := lpsScanEntries inner oracles step
          if innerScan.structuralValid then
            let offset := idx + 1
            some (closeIdx + 1, ⟨true, innerScan.typeRanges.map fun range =>
              (range.1 + offset, range.2 + offset)⟩)
          else none
        else if tok.hasText then some (idx + 1, ⟨true, []⟩)
        else none
      match afterName with
      | none => lpsFail
      | some (next, innerScan) =>
        if next == endIdx then innerScan
        else
          if (tokenAt tokens next).cls != .colon then lpsFail
          else if next + 1 >= endIdx then lpsFail
          else ⟨innerScan.structuralValid, innerScan.typeRanges ++ [(next + 1, endIdx)]⟩

/-- Scan destructuring entries with val/var consistency. -/
def lpsScanEntries (tokens : List LPSToken) (oracles : LPSOracles) (fuel : Nat) : LPSScan :=
  match fuel with
  | 0 => lpsFail
  | step + 1 =>
    if tokens.isEmpty then lpsFail
    else
      let ranges := entryRanges tokens
      if ranges.isEmpty then lpsFail
      else
        let scans := ranges.map fun range => lpsScanEntry tokens oracles step range.1 range.2
        if scans.any fun scan => !scan.structuralValid then lpsFail
        else
          let fullForms := fullFormCount tokens ranges
          if fullForms == 0 || fullForms == ranges.length then
            scans.foldl lpsJoin ⟨true, []⟩
          else lpsFail

/-- Scan one destructuring entry: optional val/var head, a name, optional
    top-level assignment with exactly one property. -/
def lpsScanEntry (tokens : List LPSToken) (oracles : LPSOracles) (fuel : Nat)
    (start endIdx : Nat) : LPSScan :=
  match fuel with
  | 0 => lpsFail
  | step + 1 =>
    let first := tokenAt tokens start
    if start >= endIdx then lpsFail
    else
      let isFullForm := isValVar first.cls
      let declStart := if isFullForm then start + 1 else start
      let declName := tokenAt tokens declStart
      if declStart >= endIdx || !declName.hasText then lpsFail
      else
        match findAssign tokens (declStart + 1) endIdx Depth.zero (endIdx - declStart + 1) with
        | some eqIdx =>
          if !isFullForm then lpsFail
          else
            let segmentScan := lpsScanSegment tokens oracles step declStart eqIdx
            if !segmentScan.structuralValid then lpsFail
            else if !(eqIdx + 1 < endIdx && eqIdx + 2 == endIdx && (tokenAt tokens (eqIdx + 1)).hasText) then lpsFail
            else segmentScan
        | none =>
          lpsScanSegment tokens oracles step declStart endIdx
end

/-- Top-level entry point: scan a lambda parameter segment given as a token
    list slice [start, end). -/
def lpsScanSegmentTop (tokens : List LPSToken) (oracles : LPSOracles) : LPSScan :=
  lpsScanSegment tokens oracles (2 * (tokens.length + 2)) 0 tokens.length

end ParserProofs.LambdaParamSegment

namespace TypeArguments.FFI

def isLambdaParameterBoundary (kind : Kind) (depth : LambdaParameterDepth) : Bool :=
  kind == .comma && depth.isTopLevel

def rawLambdaParameterRanges (input : Input) (index segmentStart : Nat)
    (depth : LambdaParameterDepth) : Nat → List (Nat × Nat)
  | 0 => [(segmentStart, index)]
  | fuel + 1 =>
    let token := input.get index
    if isLambdaParameterBoundary token.kind depth then
      (segmentStart, index) :: rawLambdaParameterRanges input (index + 1) (index + 1) {} fuel
    else
      rawLambdaParameterRanges input (index + 1) segmentStart (depth.step token.kind) fuel

def lambdaParameterRanges (input : Input) (preserveEmpty : Bool) : List (Nat × Nat) :=
  if input.count == 0 then [] else
    let ranges := rawLambdaParameterRanges input 0 0 {} input.count
    if preserveEmpty then ranges else ranges.filter fun (start, finish) => start < finish

theorem lambdaParameterRangesPreservesEmptyPolicy (input : Input) :
    lambdaParameterRanges input false =
      (lambdaParameterRanges input true).filter fun (start, finish) => start < finish := by
  by_cases empty : input.count = 0
  · simp [lambdaParameterRanges, empty]
  · simp [lambdaParameterRanges, empty]

theorem lambdaParameterBoundaryIffTopLevel (kind : Kind) (depth : LambdaParameterDepth) :
    isLambdaParameterBoundary kind depth = true ↔
      kind = .comma ∧ depth.angle = 0 ∧ depth.paren = 0 ∧ depth.bracket = 0 ∧ depth.brace = 0 := by
  simp [isLambdaParameterBoundary, LambdaParameterDepth.isTopLevel, and_assoc]

theorem commaInsideTypeArgumentsDoesNotSplit (depth : LambdaParameterDepth)
    (nested : depth.angle > 0) :
    isLambdaParameterBoundary .comma depth = false := by
  simp [isLambdaParameterBoundary, LambdaParameterDepth.isTopLevel, Nat.ne_of_gt nested]

theorem commaInsideFunctionTypeDoesNotSplit (depth : LambdaParameterDepth)
    (nested : depth.paren > 0) :
    isLambdaParameterBoundary .comma depth = false := by
  simp [isLambdaParameterBoundary, LambdaParameterDepth.isTopLevel, Nat.ne_of_gt nested]

end TypeArguments.FFI
