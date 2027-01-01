set_option warningAsError true

namespace ParserProofs.LambdaTokenScan

/-- Token classes relevant to lambda parameter segment structure. -/
inductive Cls where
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

structure Token where
  cls : Cls
  hasText : Bool
  deriving DecidableEq, Repr

structure Depth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq, Repr

def Depth.zero : Depth := ⟨0, 0, 0, 0⟩

def Depth.atTop (d : Depth) : Bool :=
  d.angle == 0 && d.paren == 0 && d.bracket == 0 && d.brace == 0

def Depth.track (d : Depth) (cls : Cls) : Depth :=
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

def tokenAt (tokens : List Token) (idx : Nat) : Token :=
  tokens.getD idx ⟨.other, false⟩

/-- Entry ranges split at top-level commas; trailing commas yield no final
    empty entry. -/
def entryRangesGo (tokens : List Token) (entryStart idx : Nat) (depth : Depth)
    (acc : List (Nat × Nat)) : Nat → List (Nat × Nat)
  | 0 =>
    if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc
  | fuel + 1 =>
    if idx < tokens.length then
      let tok := tokenAt tokens idx
      let isSplit := tok.cls == .comma && depth.atTop
      let depth' := depth.track tok.cls
      if isSplit then
        entryRangesGo tokens (idx + 1) (idx + 1) depth' (acc ++ [(entryStart, idx)]) fuel
      else
        entryRangesGo tokens entryStart (idx + 1) depth' acc fuel
    else
      if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc

def entryRanges (tokens : List Token) : List (Nat × Nat) :=
  entryRangesGo tokens 0 0 Depth.zero [] (tokens.length + 1)

private def entryRangesFastGo :
    List Token → Nat → Nat → Depth → List (Nat × Nat) → List (Nat × Nat)
  | [], entryStart, idx, _, revAcc =>
    (if entryStart < idx then (entryStart, idx) :: revAcc else revAcc).reverse
  | tok :: rest, entryStart, idx, depth, revAcc =>
    let isSplit := tok.cls == .comma && depth.atTop
    let depth' := depth.track tok.cls
    if isSplit then
      entryRangesFastGo rest (idx + 1) (idx + 1) depth' ((entryStart, idx) :: revAcc)
    else
      entryRangesFastGo rest entryStart (idx + 1) depth' revAcc

private def entryRangesFast (tokens : List Token) : List (Nat × Nat) :=
  entryRangesFastGo tokens 0 0 Depth.zero []

private theorem entryRangesFastGo_eq (tokens : List Token) (entryStart idx : Nat)
    (depth : Depth) (revAcc : List (Nat × Nat)) (fuel : Nat)
    (hidx : idx ≤ tokens.length) (hfuel : tokens.length - idx < fuel) :
    entryRangesFastGo (tokens.drop idx) entryStart idx depth revAcc =
      entryRangesGo tokens entryStart idx depth revAcc.reverse fuel := by
  induction fuel generalizing entryStart idx depth revAcc with
  | zero => omega
  | succ fuel ih =>
    rw [entryRangesGo]
    by_cases hlt : idx < tokens.length
    · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
        List.drop_eq_getElem_cons hlt
      have htok : tokenAt tokens idx = tokens[idx] := by
        simp [tokenAt, List.getD_eq_getElem?_getD, hlt]
      rw [hdrop, entryRangesFastGo, htok]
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
      simp [entryRangesFastGo]
      by_cases hstart : entryStart < tokens.length <;> simp [hstart]

@[csimp] private theorem entryRanges_eq_fast : @entryRanges = @entryRangesFast := by
  funext tokens
  symm
  simpa [entryRangesFast, entryRanges] using
    entryRangesFastGo_eq tokens 0 0 Depth.zero [] (tokens.length + 1) (Nat.zero_le _) (by omega)

def isValVar (cls : Cls) : Bool := cls == .valKw || cls == .varKw

def fullFormCount (tokens : List Token) (ranges : List (Nat × Nat)) : Nat :=
  ranges.foldl (fun acc range =>
    if isValVar (tokenAt tokens range.1).cls then acc + 1 else acc) 0

/-- First top-level `=` scanning indices [idx, endIdx). -/
def findAssign (tokens : List Token) (idx endIdx : Nat) (depth : Depth) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := tokenAt tokens idx
      if tok.cls == .assign && depth.atTop then some idx
      else findAssign tokens (idx + 1) endIdx (depth.track tok.cls) fuel

private def findAssignFastGo (rem : List Token) (idx endIdx : Nat) (depth : Depth) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let (tok, nextRem) : Token × List Token := match rem with
        | [] => (⟨.other, false⟩, [])
        | t :: rest => (t, rest)
      if tok.cls == .assign && depth.atTop then some idx
      else findAssignFastGo nextRem (idx + 1) endIdx (depth.track tok.cls) fuel

private theorem findAssignFastGo_eq (tokens : List Token) (idx endIdx : Nat) (depth : Depth)
    (fuel : Nat) :
    findAssignFastGo (tokens.drop idx) idx endIdx depth fuel =
      findAssign tokens idx endIdx depth fuel := by
  induction fuel generalizing idx depth with
  | zero => rfl
  | succ fuel ih =>
    simp only [findAssignFastGo, findAssign]
    split
    · rfl
    · by_cases hlt : idx < tokens.length
      · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
          List.drop_eq_getElem_cons hlt
        have htok : tokenAt tokens idx = tokens[idx] := by
          simp [tokenAt, List.getD_eq_getElem?_getD, hlt]
        rw [hdrop, htok]
        simp only [ih]
      · have hdrop : tokens.drop idx = [] := List.drop_eq_nil_of_le (by omega)
        have hdrop_next : tokens.drop (idx + 1) = [] := List.drop_eq_nil_of_le (by omega)
        have htok : tokenAt tokens idx = ⟨.other, false⟩ := by
          simp [tokenAt, List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega : tokens.length ≤ idx)]
        rw [hdrop, htok]
        have h := ih (idx + 1) (depth.track .other)
        rw [hdrop_next] at h
        simp only [h]

private def findAssignFast (tokens : List Token) (idx endIdx : Nat) (depth : Depth)
    (fuel : Nat) : Option Nat :=
  findAssignFastGo (tokens.drop idx) idx endIdx depth fuel

@[csimp] private theorem findAssign_eq_fast : @findAssign = @findAssignFast := by
  funext tokens idx endIdx depth fuel
  symm
  exact findAssignFastGo_eq tokens idx endIdx depth fuel

/-- Skip leading annotations through the oracle. -/
def skipAnnotationsGo (tokens : List Token) (annotationEnd : List Token → Nat → Option Nat) (endIdx idx : Nat) :
    Nat → Nat
  | 0 => idx
  | fuel + 1 =>
    if idx < endIdx && (tokenAt tokens idx).cls == .at then
      match annotationEnd tokens idx with
      | some next => skipAnnotationsGo tokens annotationEnd endIdx next fuel
      | none => idx
    else idx

/-- Closer matching the opener at openIdx, scanning within endIdx. -/
def closeIndexGo (tokens : List Token) (opener closer : Cls) (endIdx idx depth : Nat) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := tokenAt tokens idx
      if tok.cls == opener then closeIndexGo tokens opener closer endIdx (idx + 1) (depth + 1) fuel
      else if tok.cls == closer then
        if depth == 1 then some idx else closeIndexGo tokens opener closer endIdx (idx + 1) (depth - 1) fuel
      else closeIndexGo tokens opener closer endIdx (idx + 1) depth fuel

private def closeIndexFastGo (rem : List Token) (opener closer : Cls)
    (endIdx idx depth : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let (tok, nextRem) : Token × List Token := match rem with
        | [] => (⟨.other, false⟩, [])
        | t :: rest => (t, rest)
      if tok.cls == opener then closeIndexFastGo nextRem opener closer endIdx (idx + 1) (depth + 1) fuel
      else if tok.cls == closer then
        if depth == 1 then some idx else closeIndexFastGo nextRem opener closer endIdx (idx + 1) (depth - 1) fuel
      else closeIndexFastGo nextRem opener closer endIdx (idx + 1) depth fuel

private theorem closeIndexFastGo_eq (tokens : List Token) (opener closer : Cls)
    (endIdx idx depth fuel : Nat) :
    closeIndexFastGo (tokens.drop idx) opener closer endIdx idx depth fuel =
      closeIndexGo tokens opener closer endIdx idx depth fuel := by
  induction fuel generalizing idx depth with
  | zero => rfl
  | succ fuel ih =>
    simp only [closeIndexFastGo, closeIndexGo]
    split
    · rfl
    · by_cases hlt : idx < tokens.length
      · have hdrop : tokens.drop idx = tokens[idx] :: tokens.drop (idx + 1) :=
          List.drop_eq_getElem_cons hlt
        have htok : tokenAt tokens idx = tokens[idx] := by
          simp [tokenAt, List.getD_eq_getElem?_getD, hlt]
        rw [hdrop, htok]
        simp only [ih]
      · have hdrop : tokens.drop idx = [] := List.drop_eq_nil_of_le (by omega)
        have hdrop_next : tokens.drop (idx + 1) = [] := List.drop_eq_nil_of_le (by omega)
        have htok : tokenAt tokens idx = ⟨.other, false⟩ := by
          simp [tokenAt, List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega : tokens.length ≤ idx)]
        rw [hdrop, htok]
        simp only [show ∀ d, closeIndexFastGo [] opener closer endIdx (idx + 1) d fuel =
            closeIndexGo tokens opener closer endIdx (idx + 1) d fuel from fun d => by
          simpa [hdrop_next] using ih (idx + 1) d]

private def closeIndexGoFast (tokens : List Token) (opener closer : Cls)
    (endIdx idx depth fuel : Nat) : Option Nat :=
  closeIndexFastGo (tokens.drop idx) opener closer endIdx idx depth fuel

@[csimp] private theorem closeIndexGo_eq_fast : @closeIndexGo = @closeIndexGoFast := by
  funext tokens opener closer endIdx idx depth fuel
  symm
  exact closeIndexFastGo_eq tokens opener closer endIdx idx depth fuel

def closeIndex (tokens : List Token) (openIdx endIdx : Nat) : Option Nat :=
  let opener := tokenAt tokens openIdx
  let closer :=
    if opener.cls == .lparen then Cls.rparen
    else if opener.cls == .lbracket then Cls.rbracket
    else Cls.other
  if closer == .other then none
  else closeIndexGo tokens opener.cls closer endIdx openIdx 0 (endIdx - openIdx + 1)

end ParserProofs.LambdaTokenScan
