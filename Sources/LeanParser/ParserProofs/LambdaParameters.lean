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

namespace ParserProofs.LambdaParamSegment

/-- Token classes relevant to lambda parameter segment structure. -/
inductive LPSCls where
  | comma
  | assign
  | valKw
  | varKw
  | lparen
  | rparen
  | lbracket
  | rbracket
  | lbrace
  | rbrace
  | lessThan
  | greaterThan
  | at
  | colon
  | templateExprStart
  | templateExprEnd
  | other
  deriving DecidableEq, Repr

structure LPSToken where
  cls : LPSCls
  hasText : Bool
  deriving DecidableEq, Repr

structure LPSDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq, Repr

def LPSDepth.zero : LPSDepth := ⟨0, 0, 0, 0⟩

def LPSDepth.atTop (d : LPSDepth) : Bool :=
  d.angle == 0 && d.paren == 0 && d.bracket == 0 && d.brace == 0

def LPSDepth.track (d : LPSDepth) (cls : LPSCls) : LPSDepth :=
  match cls with
  | .lessThan => { d with angle := d.angle + 1 }
  | .greaterThan => { d with angle := d.angle.pred }
  | .lparen => { d with paren := d.paren + 1 }
  | .rparen => { d with paren := d.paren.pred }
  | .lbracket => { d with bracket := d.bracket + 1 }
  | .rbracket => { d with bracket := d.bracket.pred }
  | .lbrace => { d with brace := d.brace + 1 }
  | .rbrace => { d with brace := d.brace.pred }
  | _ => d

/-- Annotation oracle: positions of `@` map to the index after the parsed
    annotation (0 encodes "no annotation parses"). Stays in Swift. -/
structure LPSOracles where
  annotationEnd : List LPSToken → Nat → Option Nat

def lpsTok (tokens : List LPSToken) (idx : Nat) : LPSToken :=
  tokens.getD idx ⟨.other, false⟩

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

/-- Entry ranges split at top-level commas; trailing commas yield no final
    empty entry. -/
def lpsEntryRangesGo (tokens : List LPSToken) (entryStart idx : Nat) (depth : LPSDepth)
    (acc : List (Nat × Nat)) : Nat → List (Nat × Nat)
  | 0 =>
    if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc
  | fuel + 1 =>
    if idx < tokens.length then
      let tok := lpsTok tokens idx
      let isSplit := tok.cls == .comma && depth.atTop
      let depth' := depth.track tok.cls
      if isSplit then
        lpsEntryRangesGo tokens (idx + 1) (idx + 1) depth' (acc ++ [(entryStart, idx)]) fuel
      else
        lpsEntryRangesGo tokens entryStart (idx + 1) depth' acc fuel
    else
      if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc

def lpsEntryRanges (tokens : List LPSToken) : List (Nat × Nat) :=
  lpsEntryRangesGo tokens 0 0 LPSDepth.zero [] (tokens.length + 1)

private def lpsEntryRangesFastGo :
    List LPSToken → Nat → Nat → LPSDepth → List (Nat × Nat) → List (Nat × Nat)
  | [], entryStart, idx, _, revAcc =>
    (if entryStart < idx then (entryStart, idx) :: revAcc else revAcc).reverse
  | tok :: rest, entryStart, idx, depth, revAcc =>
    let isSplit := tok.cls == .comma && depth.atTop
    let depth' := depth.track tok.cls
    if isSplit then
      lpsEntryRangesFastGo rest (idx + 1) (idx + 1) depth' ((entryStart, idx) :: revAcc)
    else
      lpsEntryRangesFastGo rest entryStart (idx + 1) depth' revAcc

private def lpsEntryRangesFast (tokens : List LPSToken) : List (Nat × Nat) :=
  lpsEntryRangesFastGo tokens 0 0 LPSDepth.zero []

private theorem lpsEntryRangesFastGo_eq (tokens : List LPSToken) (entryStart idx : Nat)
    (depth : LPSDepth) (revAcc : List (Nat × Nat)) (fuel : Nat)
    (hidx : idx ≤ tokens.length) (hfuel : tokens.length - idx < fuel) :
    lpsEntryRangesFastGo (tokens.drop idx) entryStart idx depth revAcc =
      lpsEntryRangesGo tokens entryStart idx depth revAcc.reverse fuel := by
  induction fuel generalizing entryStart idx depth revAcc with
  | zero => omega
  | succ fuel ih =>
    rw [lpsEntryRangesGo]
    by_cases hlt : idx < tokens.length
    · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
        List.drop_eq_getElem_cons hlt
      have htok : lpsTok tokens idx = tokens[idx] := by
        simp [lpsTok, List.getD_eq_getElem?_getD, hlt]
      rw [hdrop, lpsEntryRangesFastGo, htok]
      simp only [hlt, ↓reduceIte]
      by_cases hsplit : (tokens[idx].cls == .comma && depth.atTop) = true
      · simp only [hsplit, ↓reduceIte]
        have h := ih (idx + 1) (idx + 1) (depth.track tokens[idx].cls)
          ((entryStart, idx) :: revAcc) (by omega) (by omega)
        simpa [List.reverse_cons] using h
      · simp only [hsplit, Bool.false_eq_true, ↓reduceIte]
        exact ih entryStart (idx + 1) (depth.track tokens[idx].cls) revAcc (by omega) (by omega)
    · have heq : idx = tokens.length := by omega
      subst heq
      simp [lpsEntryRangesFastGo]
      by_cases hstart : entryStart < tokens.length <;> simp [hstart]

@[csimp] private theorem lpsEntryRanges_eq_fast : @lpsEntryRanges = @lpsEntryRangesFast := by
  funext tokens
  symm
  simpa [lpsEntryRangesFast, lpsEntryRanges] using
    lpsEntryRangesFastGo_eq tokens 0 0 LPSDepth.zero [] (tokens.length + 1) (Nat.zero_le _) (by omega)

def lpsIsValVar (cls : LPSCls) : Bool := cls == .valKw || cls == .varKw

/-- First top-level `=` scanning indices [idx, endIdx). -/
def lpsFindAssign (tokens : List LPSToken) (idx endIdx : Nat) (depth : LPSDepth) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := lpsTok tokens idx
      if tok.cls == .assign && depth.atTop then some idx
      else lpsFindAssign tokens (idx + 1) endIdx (depth.track tok.cls) fuel

private def lpsFindAssignFastGo (rem : List LPSToken) (idx endIdx : Nat) (depth : LPSDepth) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let (tok, nextRem) : LPSToken × List LPSToken := match rem with
        | [] => (⟨.other, false⟩, [])
        | t :: rest => (t, rest)
      if tok.cls == .assign && depth.atTop then some idx
      else lpsFindAssignFastGo nextRem (idx + 1) endIdx (depth.track tok.cls) fuel

private theorem lpsFindAssignFastGo_eq (tokens : List LPSToken) (idx endIdx : Nat) (depth : LPSDepth)
    (fuel : Nat) :
    lpsFindAssignFastGo (tokens.drop idx) idx endIdx depth fuel =
      lpsFindAssign tokens idx endIdx depth fuel := by
  induction fuel generalizing idx depth with
  | zero => rfl
  | succ fuel ih =>
    simp only [lpsFindAssignFastGo, lpsFindAssign]
    split
    · rfl
    · by_cases hlt : idx < tokens.length
      · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
          List.drop_eq_getElem_cons hlt
        have htok : lpsTok tokens idx = tokens[idx] := by
          simp [lpsTok, List.getD_eq_getElem?_getD, hlt]
        rw [hdrop, htok]
        simp only [ih]
      · have hdrop : tokens.drop idx = [] := List.drop_eq_nil_of_le (by omega)
        have hdrop_next : tokens.drop (idx + 1) = [] := List.drop_eq_nil_of_le (by omega)
        have htok : lpsTok tokens idx = ⟨.other, false⟩ := by
          simp [lpsTok, List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega : tokens.length ≤ idx)]
        rw [hdrop, htok]
        have h := ih (idx + 1) (depth.track .other)
        rw [hdrop_next] at h
        simp only [h]

private def lpsFindAssignFast (tokens : List LPSToken) (idx endIdx : Nat) (depth : LPSDepth)
    (fuel : Nat) : Option Nat :=
  lpsFindAssignFastGo (tokens.drop idx) idx endIdx depth fuel

@[csimp] private theorem lpsFindAssign_eq_fast : @lpsFindAssign = @lpsFindAssignFast := by
  funext tokens idx endIdx depth fuel
  symm
  exact lpsFindAssignFastGo_eq tokens idx endIdx depth fuel

/-- Skip leading annotations through the oracle. -/
def lpsSkipAnnotationsGo (tokens : List LPSToken) (oracles : LPSOracles) (endIdx idx : Nat) :
    Nat → Nat
  | 0 => idx
  | fuel + 1 =>
    if idx < endIdx && (lpsTok tokens idx).cls == .at then
      match oracles.annotationEnd tokens idx with
      | some next => lpsSkipAnnotationsGo tokens oracles endIdx next fuel
      | none => idx
    else idx

/-- Closer matching the opener at openIdx, scanning within endIdx. -/
def lpsCloseIndexGo (tokens : List LPSToken) (opener closer : LPSCls) (endIdx idx depth : Nat) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := lpsTok tokens idx
      if tok.cls == opener then lpsCloseIndexGo tokens opener closer endIdx (idx + 1) (depth + 1) fuel
      else if tok.cls == closer then
        if depth == 1 then some idx else lpsCloseIndexGo tokens opener closer endIdx (idx + 1) (depth - 1) fuel
      else lpsCloseIndexGo tokens opener closer endIdx (idx + 1) depth fuel

private def lpsCloseIndexFastGo (rem : List LPSToken) (opener closer : LPSCls)
    (endIdx idx depth : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let (tok, nextRem) : LPSToken × List LPSToken := match rem with
        | [] => (⟨.other, false⟩, [])
        | t :: rest => (t, rest)
      if tok.cls == opener then lpsCloseIndexFastGo nextRem opener closer endIdx (idx + 1) (depth + 1) fuel
      else if tok.cls == closer then
        if depth == 1 then some idx else lpsCloseIndexFastGo nextRem opener closer endIdx (idx + 1) (depth - 1) fuel
      else lpsCloseIndexFastGo nextRem opener closer endIdx (idx + 1) depth fuel

private theorem lpsCloseIndexFastGo_eq (tokens : List LPSToken) (opener closer : LPSCls)
    (endIdx idx depth fuel : Nat) :
    lpsCloseIndexFastGo (tokens.drop idx) opener closer endIdx idx depth fuel =
      lpsCloseIndexGo tokens opener closer endIdx idx depth fuel := by
  induction fuel generalizing idx depth with
  | zero => rfl
  | succ fuel ih =>
    simp only [lpsCloseIndexFastGo, lpsCloseIndexGo]
    split
    · rfl
    · by_cases hlt : idx < tokens.length
      · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
          List.drop_eq_getElem_cons hlt
        have htok : lpsTok tokens idx = tokens[idx] := by
          simp [lpsTok, List.getD_eq_getElem?_getD, hlt]
        rw [hdrop, htok]
        simp only [ih]
      · have hdrop : tokens.drop idx = [] := List.drop_eq_nil_of_le (by omega)
        have hdrop_next : tokens.drop (idx + 1) = [] := List.drop_eq_nil_of_le (by omega)
        have htok : lpsTok tokens idx = ⟨.other, false⟩ := by
          simp [lpsTok, List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega : tokens.length ≤ idx)]
        rw [hdrop, htok]
        simp only [show ∀ d, lpsCloseIndexFastGo [] opener closer endIdx (idx + 1) d fuel =
            lpsCloseIndexGo tokens opener closer endIdx (idx + 1) d fuel from fun d => by
          simpa [hdrop_next] using ih (idx + 1) d]

private def lpsCloseIndexGoFast (tokens : List LPSToken) (opener closer : LPSCls)
    (endIdx idx depth fuel : Nat) : Option Nat :=
  lpsCloseIndexFastGo (tokens.drop idx) opener closer endIdx idx depth fuel

@[csimp] private theorem lpsCloseIndexGo_eq_fast : @lpsCloseIndexGo = @lpsCloseIndexGoFast := by
  funext tokens opener closer endIdx idx depth fuel
  symm
  exact lpsCloseIndexFastGo_eq tokens opener closer endIdx idx depth fuel

def lpsCloseIndex (tokens : List LPSToken) (openIdx endIdx : Nat) : Option Nat :=
  let opener := lpsTok tokens openIdx
  let closer :=
    if opener.cls == .lparen then LPSCls.rparen
    else if opener.cls == .lbracket then LPSCls.rbracket
    else LPSCls.other
  if closer == .other then none
  else lpsCloseIndexGo tokens opener.cls closer endIdx openIdx 0 (endIdx - openIdx + 1)

mutual
/-- Scan a lambda parameter segment over tokens[start, end): leading
    annotations, a nested destructuring group or a name, then an optional
    colon+type boundary. -/
def lpsScanSegment (tokens : List LPSToken) (oracles : LPSOracles) (fuel : Nat)
    (start endIdx : Nat) : LPSScan :=
  match fuel with
  | 0 => lpsFail
  | step + 1 =>
    let idx := lpsSkipAnnotationsGo tokens oracles endIdx start (endIdx - start + 1)
    if idx >= endIdx then lpsFail
    else
      let tok := lpsTok tokens idx
      let afterName : Option (Nat × LPSScan) :=
        if tok.cls == .lparen || tok.cls == .lbracket then do
          let closeIdx ← lpsCloseIndex tokens idx endIdx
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
          if (lpsTok tokens next).cls != .colon then lpsFail
          else if next + 1 >= endIdx then lpsFail
          else ⟨innerScan.structuralValid, innerScan.typeRanges ++ [(next + 1, endIdx)]⟩

/-- Scan destructuring entries with val/var consistency. -/
def lpsScanEntries (tokens : List LPSToken) (oracles : LPSOracles) (fuel : Nat) : LPSScan :=
  match fuel with
  | 0 => lpsFail
  | step + 1 =>
    if tokens.isEmpty then lpsFail
    else
      let ranges := lpsEntryRanges tokens
      if ranges.isEmpty then lpsFail
      else
        let scans := ranges.map fun range => lpsScanEntry tokens oracles step range.1 range.2
        if scans.any fun scan => !scan.structuralValid then lpsFail
        else
          let fullForms := ranges.foldl (fun acc range =>
            if lpsIsValVar (lpsTok tokens range.1).cls then acc + 1 else acc) 0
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
    let first := lpsTok tokens start
    if start >= endIdx then lpsFail
    else
      let isFullForm := lpsIsValVar first.cls
      let declStart := if isFullForm then start + 1 else start
      let declName := lpsTok tokens declStart
      if declStart >= endIdx || !declName.hasText then lpsFail
      else
        match lpsFindAssign tokens (declStart + 1) endIdx LPSDepth.zero (endIdx - declStart + 1) with
        | some eqIdx =>
          if !isFullForm then lpsFail
          else
            let segmentScan := lpsScanSegment tokens oracles step declStart eqIdx
            if !segmentScan.structuralValid then lpsFail
            else if !(eqIdx + 1 < endIdx && eqIdx + 2 == endIdx && (lpsTok tokens (eqIdx + 1)).hasText) then lpsFail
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

private def inputFromKinds (kinds : List Kind) : Input :=
  ⟨kinds.length, fun index => { kind := (kinds[index]?).getD .eof }⟩

example : lambdaParameterRanges (inputFromKinds [.comma, .identifier, .comma, .comma]) true =
    [(0, 0), (1, 2), (3, 3), (4, 4)] := by
  decide

example : lambdaParameterRanges (inputFromKinds [.comma, .identifier, .comma, .comma]) false =
    [(1, 2)] := by
  decide

example : lambdaParameterRanges
    (inputFromKinds [.identifier, .colon, .identifier, .openAngle, .identifier, .comma,
      .identifier, .closeAngle, .comma, .identifier]) true = [(0, 8), (9, 10)] := by
  decide

example : lambdaParameterRanges
    (inputFromKinds [.openParen, .identifier, .comma, .identifier, .closeParen, .comma,
      .identifier]) true = [(0, 5), (6, 7)] := by
  decide

end TypeArguments.FFI
