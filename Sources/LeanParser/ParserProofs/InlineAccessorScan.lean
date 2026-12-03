/-!
# Inline accessor start scan (KUU-4793)

Models `inlineAccessorStartIndex` in `BuildASTPhase+PropertyParsing.swift`:
a forward search for the first `get`/`set` soft keyword that forms a real
accessor — not dotted, followed by a balanced parameter list, an optional
`: Type` annotation, and an `=` or `{` body start — plus the bare default
setter case (`set` optionally followed by one trailing semicolon when the
property declares a type).

Token classes:
- 0: other
- 1: `get` soft keyword
- 2: `set` soft keyword
- 3: `.`    4: `?.`   5: `(`   6: `)`   7: `:`   8: `=`   9: `{`
- 10: `}`   11: `;`   12: `<`  13: `>`  14: `[`  15: `]`
- 16: templateExprStart  17: templateExprEnd
- 18: `val`/`var` keyword  19: `by` soft keyword
- 20: visibility keyword (public/private/internal/protected/inline)

The scan is purely structural: no host oracles. `BracketDepth.isAtTopLevel`
counts only paren/bracket/brace, matching the host.
-/

namespace ParserProofs

/-- Depth state mirroring `BracketDepth` (angle and template tracked but
    excluded from the top-level test). -/
structure IADepth where
  paren : Nat
  bracket : Nat
  brace : Nat
  deriving Repr, DecidableEq

def IADepth.isTop (d : IADepth) : Bool :=
  d.paren == 0 && d.bracket == 0 && d.brace == 0

def IADepth.track (d : IADepth) (c : Nat) : IADepth :=
  match c with
  | 5 => { d with paren := d.paren + 1 }
  | 6 => { d with paren := d.paren - 1 }
  | 9 => { d with brace := d.brace + 1 }
  | 10 => { d with brace := d.brace - 1 }
  | 14 => { d with bracket := d.bracket + 1 }
  | 15 => { d with bracket := d.bracket - 1 }
  | _ => d

/-- Bare-setter pfx state: continuously updated as the forward scan passes
    over tokens, so no backward pass is ever needed. -/
structure IAPrefixState where
  hasValVar : Bool
  depth : IADepth
  sawColon : Bool
  sawTypeToken : Bool
  invalid : Bool  -- top-level `=` or `by` since the last val/var
  deriving Repr, DecidableEq

def iaPrefixInit : IAPrefixState :=
  { hasValVar := false, depth := ⟨0, 0, 0⟩, sawColon := false,
    sawTypeToken := false, invalid := false }

/-- Per-token update of the bare-setter pfx state, replicating
    `isBareDefaultSetter`'s forward pass. A val/var token resets the state
    (the host searches the whole pfx depth-blind for the last val/var). -/
def iaPrefixUpdate (st : IAPrefixState) (c : Nat) : IAPrefixState :=
  if c == 18 then
    { iaPrefixInit with hasValVar := true, depth := iaPrefixInit.depth.track c }
  else
    let top := st.depth.isTop
    let sawColon := st.sawColon || (top && c == 7)
    let invalid := st.invalid || (top && (c == 8 || c == 19))
    -- The host checks `sawTypeSeparator` after updating it, so the colon
    -- token itself counts as a type token; replicate exactly.
    let sawTypeToken :=
      st.sawTypeToken || (top && sawColon && c != 20)
    { st with
      depth := st.depth.track c
      sawColon := sawColon
      sawTypeToken := sawTypeToken
      invalid := invalid }

/-- Skip a balanced parenthesised group. The input list starts at the token
    AFTER the candidate keyword and the head must be `(`. Returns the
    remaining tokens after the matching `)`, or none when unbalanced. -/
def iaSkipParens : Nat → List Nat → Option (List Nat)
  | _, [] => none
  | depth, c :: rest =>
    if c == 5 then iaSkipParens (depth + 1) rest
    else if c == 6 then
      if depth == 1 then some rest else iaSkipParens (depth - 1) rest
    else iaSkipParens depth rest

/-- Scan a `: Type` annotation: consume tokens with depth tracking until a
    top-level `=` or `{` (not consumed) or the input ends. -/
def iaSkipType : IADepth → List Nat → List Nat
  | _, [] => []
  | d, c :: rest =>
    if d.isTop && (c == 8 || c == 9) then c :: rest
    else iaSkipType (d.track c) rest

/-- The outcome of evaluating one candidate position. -/
inductive IACandidate where
  | found
  | notCandidate
  | keepSearching
  deriving Repr, DecidableEq

/-- Evaluate a get/set candidate at the head position. `rest` is the token
    list after the keyword; `pfx` is the bare-setter state as updated
    through the keyword itself; `sibling` is bodyIsSiblingBlock. -/
def iaEvalCandidate (c : Nat) (rest : List Nat) (pfx : IAPrefixState) (sibling : Bool) : IACandidate :=
  -- Bare default setter: `set` at end or `set` with exactly one trailing `;`.
  if c == 2 then
    let bareShape := rest.isEmpty || rest == [11]
    if bareShape && pfx.hasValVar && pfx.sawColon && pfx.sawTypeToken && !pfx.invalid then
      .found
    else if rest.isEmpty then
      .keepSearching
    else
      iaParenCase rest sibling
  else
    iaParenCase rest sibling
where
  iaParenCase (rest : List Nat) (sibling : Bool) : IACandidate :=
    match rest with
    | 5 :: afterOpen =>
      match iaSkipParens 1 afterOpen with
      | none => .keepSearching
      | some afterClose =>
        let afterType :=
          match afterClose with
          | 7 :: typeRest => iaSkipType ⟨0, 0, 0⟩ typeRest
          | _ => afterClose
        match afterType with
        | [] => if sibling then .found else .keepSearching
        | c2 :: _ =>
          if c2 == 8 || c2 == 9 then .found else .keepSearching
    | _ => .keepSearching

/-- Main forward search. `idx` is the absolute index of the head token.
    Returns the 1-based index of the first real accessor, or 0. -/
def iaScanAux : List Nat → Nat → IAPrefixState → Bool → Nat → Nat
  | [], _, _, _, _ => 0
  | c :: rest, idx, pfx, sibling, prev =>
    let pfx' := iaPrefixUpdate pfx c
    let isAccessorKw := c == 1 || c == 2
    let dotted := prev == 3 || prev == 4
    if isAccessorKw && !dotted then
      match iaEvalCandidate c rest pfx' sibling with
      | .found => idx
      | _ => iaScanAux rest (idx + 1) pfx' sibling c
    else
      iaScanAux rest (idx + 1) pfx' sibling c

/-- Entry point: scan classified tokens, returning the 1-based accessor index
    (0 = none). `sibling` is the host's bodyIsSiblingBlock flag. -/
def iaScan (tokens : List Nat) (sibling : Bool) : Nat :=
  iaScanAux tokens 1 iaPrefixInit sibling 0

end ParserProofs
