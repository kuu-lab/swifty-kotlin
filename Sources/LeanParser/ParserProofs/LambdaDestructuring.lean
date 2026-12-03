set_option warningAsError true

namespace ParserProofs.LambdaDestructuring

/-- Token classes relevant to destructuring-entry structure. -/
inductive LDCls where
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

structure LDToken where
  cls : LDCls
  hasText : Bool
  deriving DecidableEq, Repr

/-- Bracket depth tracker mirroring BuildASTPhase.BracketDepth. -/
structure LDDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq, Repr

def LDDepth.zero : LDDepth := ⟨0, 0, 0, 0⟩

def LDDepth.atTop (d : LDDepth) : Bool :=
  d.angle == 0 && d.paren == 0 && d.bracket == 0 && d.brace == 0

def LDDepth.track (d : LDDepth) (cls : LDCls) : LDDepth :=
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

/-- Oracles for the parts that stay in Swift. Callers must evaluate them
    lazily, mirroring the original short-circuiting. -/
structure LDOracles where
  annotationEnd : List LDToken → Nat → Option Nat
  typeWellFormed : List LDToken → Nat → Nat → Bool

def ldTok (tokens : List LDToken) (idx : Nat) : LDToken :=
  tokens.getD idx ⟨.other, false⟩

/-- Entry range splitting: positions of top-level commas delimit entries; a
    trailing comma yields no final empty entry, matching the Swift loop. -/
def ldEntryRangesGo (tokens : List LDToken) (entryStart idx : Nat) (depth : LDDepth)
    (acc : List (Nat × Nat)) : Nat → List (Nat × Nat)
  | 0 =>
    if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc
  | fuel + 1 =>
    if idx < tokens.length then
      let tok := ldTok tokens idx
      let isSplit := tok.cls == .comma && depth.atTop
      let depth' := depth.track tok.cls
      if isSplit then
        ldEntryRangesGo tokens (idx + 1) (idx + 1) depth' (acc ++ [(entryStart, idx)]) fuel
      else
        ldEntryRangesGo tokens entryStart (idx + 1) depth' acc fuel
    else
      if entryStart < tokens.length then acc ++ [(entryStart, tokens.length)] else acc

def ldEntryRanges (tokens : List LDToken) : List (Nat × Nat) :=
  ldEntryRangesGo tokens 0 0 LDDepth.zero [] (tokens.length + 1)

def ldIsValVar (cls : LDCls) : Bool := cls == .valKw || cls == .varKw

def ldFullFormCount (tokens : List LDToken) (ranges : List (Nat × Nat)) : Nat :=
  ranges.foldl (fun acc range =>
    if ldIsValVar (ldTok tokens range.1).cls then acc + 1 else acc) 0

/-- Find the first top-level `=` scanning indices (nameIdx, endIdx), i.e. the
    Swift `declaration.indices.dropFirst()` loop starting after the name. -/
def ldFindAssign (tokens : List LDToken) (idx endIdx : Nat) (depth : LDDepth) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := ldTok tokens idx
      if tok.cls == .assign && depth.atTop then some idx
      else ldFindAssign tokens (idx + 1) endIdx (depth.track tok.cls) fuel

/-- Skip leading annotations: each `@` must parse via the oracle. -/
def ldSkipAnnotationsGo (tokens : List LDToken) (oracles : LDOracles) (endIdx idx : Nat) :
    Nat → Nat
  | 0 => idx
  | fuel + 1 =>
    if idx < endIdx && (ldTok tokens idx).cls == .at then
      match oracles.annotationEnd tokens idx with
      | some next => ldSkipAnnotationsGo tokens oracles endIdx next fuel
      | none => idx
    else idx

def ldSkipAnnotations (tokens : List LDToken) (oracles : LDOracles) (start endIdx : Nat) : Nat :=
  ldSkipAnnotationsGo tokens oracles endIdx start (endIdx - start + 1)

/-- Find the index of the closer matching the opener at `openIdx`. -/
def ldCloseIndexGo (tokens : List LDToken) (opener closer : LDCls) (endIdx idx depth : Nat) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if idx >= endIdx then none
    else
      let tok := ldTok tokens idx
      if tok.cls == opener then ldCloseIndexGo tokens opener closer endIdx (idx + 1) (depth + 1) fuel
      else if tok.cls == closer then
        if depth == 1 then some idx else ldCloseIndexGo tokens opener closer endIdx (idx + 1) (depth - 1) fuel
      else ldCloseIndexGo tokens opener closer endIdx (idx + 1) depth fuel

def ldCloseIndex (tokens : List LDToken) (openIdx endIdx : Nat) : Option Nat :=
  let opener := ldTok tokens openIdx
  let closer :=
    if opener.cls == .lparen then LDCls.rparen
    else if opener.cls == .lbracket then LDCls.rbracket
    else LDCls.other
  if closer == .other then none
  else ldCloseIndexGo tokens opener.cls closer endIdx openIdx 0 (endIdx - openIdx + 1)

mutual
/-- isDestructuringEntries over a token list: every split entry must be valid,
    and either no entry or every entry uses the val/var full form. -/
def ldIsEntries (tokens : List LDToken) (oracles : LDOracles) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    if tokens.isEmpty then false
    else
      let ranges := ldEntryRanges tokens
      if ranges.isEmpty then false
      else if !(ranges.all fun range => ldIsEntry tokens oracles fuel range.1 range.2) then false
      else
        let fullForms := ldFullFormCount tokens ranges
        fullForms == 0 || fullForms == ranges.length

/-- isDestructuringEntry over tokens[start, end). -/
def ldIsEntry (tokens : List LDToken) (oracles : LDOracles) (fuel : Nat)
    (start endIdx : Nat) : Bool :=
  match fuel with
  | 0 => false
  | step + 1 =>
    let first := ldTok tokens start
    if start >= endIdx then false
    else
      let isFullForm := ldIsValVar first.cls
      let declStart := if isFullForm then start + 1 else start
      let declName := ldTok tokens declStart
      if declStart >= endIdx || !declName.hasText then false
      else
        match ldFindAssign tokens (declStart + 1) endIdx LDDepth.zero (endIdx - declStart + 1) with
        | some eqIdx =>
          isFullForm &&
            ldWellFormed tokens oracles step declStart eqIdx &&
            (eqIdx + 1 < endIdx) &&
            (eqIdx + 2 == endIdx) &&
            (ldTok tokens (eqIdx + 1)).hasText
        | none =>
          ldWellFormed tokens oracles step declStart endIdx

/-- isWellFormedLambdaParamSegment over tokens[start, end). -/
def ldWellFormed (tokens : List LDToken) (oracles : LDOracles) (fuel : Nat)
    (start endIdx : Nat) : Bool :=
  match fuel with
  | 0 => false
  | step + 1 =>
    let idx := ldSkipAnnotations tokens oracles start endIdx
    if idx >= endIdx then false
    else
      let tok := ldTok tokens idx
      let afterName :=
        if tok.cls == .lparen || tok.cls == .lbracket then
          match ldCloseIndex tokens idx endIdx with
          | none => none
          | some closeIdx =>
            let inner := (tokens.drop (idx + 1)).take (closeIdx - (idx + 1))
            if ldIsEntries inner oracles step then some (closeIdx + 1) else none
        else if tok.hasText then some (idx + 1)
        else none
      match afterName with
      | none => false
      | some next =>
        if next == endIdx then true
        else
          if (ldTok tokens next).cls != .colon then false
          else if next + 1 >= endIdx then false
          else oracles.typeWellFormed tokens (next + 1) endIdx
end

/-- Per-entry structural parse result; positions refer to the token list. -/
structure LDEntry where
  nameIndex : Nat
  hasValVar : Bool
  mutable : Bool
  propertyIndex : Option Nat
  deriving DecidableEq, Repr

def ldParseEntry (tokens : List LDToken) (start endIdx : Nat) : Option LDEntry :=
  if start >= endIdx then none
  else
    let first := ldTok tokens start
    let hasValVar := ldIsValVar first.cls
    let nameIdx := if hasValVar then start + 1 else start
    if nameIdx >= endIdx then none
    else
      let name := ldTok tokens nameIdx
      if !name.hasText then none
      else
        match ldFindAssign tokens (nameIdx + 1) endIdx LDDepth.zero (endIdx - nameIdx + 1) with
        | some eqIdx =>
          if eqIdx + 1 < endIdx && (ldTok tokens (eqIdx + 1)).hasText then
            some ⟨nameIdx, hasValVar, first.cls == .varKw, some (eqIdx + 1)⟩
          else some ⟨nameIdx, hasValVar, first.cls == .varKw, none⟩
        | none => some ⟨nameIdx, hasValVar, first.cls == .varKw, none⟩

/-- parseDestructuringEntries over the same ranges the validator iterates. -/
def ldParseEntries (tokens : List LDToken) : List LDEntry :=
  ldEntryRanges tokens |>.filterMap fun range => ldParseEntry tokens range.1 range.2

/-- The mutable flag list is empty unless at least one entry used val/var. -/
def ldMutableFlags (entries : List LDEntry) : List Bool :=
  if entries.any (·.hasValVar) then entries.map (·.mutable) else []

end ParserProofs.LambdaDestructuring
