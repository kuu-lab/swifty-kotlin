set_option warningAsError true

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
        if tok.cls == .lparen || tok.cls == .lbracket then
          match lpsCloseIndex tokens idx endIdx with
          | none => none
          | some closeIdx =>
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
