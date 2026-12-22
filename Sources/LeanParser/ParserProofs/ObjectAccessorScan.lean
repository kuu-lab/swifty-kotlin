/-!
# Object-literal property accessor start scan (KUU-4790)

Models `topLevelAccessorStartIndex` in
`BuildASTPhase+ExpressionParserObjectLiteralMembers.swift`: a forward search
for the first `get`/`set` soft keyword at bracket/brace/paren top level that
forms a real accessor header — followed by a balanced parameter list and an
`=` or `{` body start (or the end of input when incomplete headers are
allowed). A candidate directly preceded by a line-end continuation operator
or `!` is a use, not a declaration, and is skipped.

Token classes (word = class + 256 * isLineEndContinuationOperator):
- 0: other        1: `get`    2: `set`    5: `(`    6: `)`
- 7: `=`          8: `{`      9: `}`      10: `[`   11: `]`
- 12: `!`         13: templateExprStart   14: templateExprEnd
-/

namespace ParserProofs

structure OADepth where
  paren : Nat
  bracket : Nat
  brace : Nat
  deriving Repr, DecidableEq

def OADepth.isTop (d : OADepth) : Bool :=
  d.paren == 0 && d.bracket == 0 && d.brace == 0

def OADepth.track (d : OADepth) (c : Nat) : OADepth :=
  match c % 256 with
  | 5 => { d with paren := d.paren + 1 }
  | 6 => { d with paren := d.paren - 1 }
  | 8 => { d with brace := d.brace + 1 }
  | 9 => { d with brace := d.brace - 1 }
  | 10 => { d with bracket := d.bracket + 1 }
  | 11 => { d with bracket := d.bracket - 1 }
  | _ => d

/-- Skip a balanced parenthesised group starting after the opening `(`.
    Returns the remaining tokens after the matching `)`. -/
def oaSkipParens : Nat → List Nat → Option (List Nat)
  | _, [] => none
  | depth, c :: rest =>
    match c % 256 with
    | 5 => oaSkipParens (depth + 1) rest
    | 6 => if depth == 1 then some rest else oaSkipParens (depth - 1) rest
    | _ => oaSkipParens depth rest

private def oaHasHeader (rest : List Nat) (allowIncomplete : Bool) : Bool :=
  match rest with
  | openParen :: afterOpen =>
    if openParen % 256 != 5 then false
    else
      match oaSkipParens 1 afterOpen with
      | none => false
      | some [] => allowIncomplete
      | some (body :: _) => body % 256 == 7 || body % 256 == 8
  | [] => false

private def oaScanAux (startIdx : Nat) (allowIncomplete stopAtFirst : Bool) :
    List Nat → Nat → OADepth → Nat → List Nat → List Nat
  | [], _, _, _, found => found.reverse
  | token :: rest, idx, depth, prev, found =>
    let kind := token % 256
    let isAccessor := idx >= startIdx && (kind == 1 || kind == 2) && depth.isTop &&
      !(prev / 256 == 1 || prev % 256 == 12) && oaHasHeader rest allowIncomplete
    if isAccessor && stopAtFirst then [idx]
    else
      let found := if isAccessor then idx :: found else found
      oaScanAux startIdx allowIncomplete stopAtFirst rest (idx + 1) (depth.track token) token found

/-- Search from `startIdx` (one-based), returning the first accessor position or zero. -/
def oaScan (tokens : List Nat) (startIdx : Nat) (allowIncomplete : Bool) : Nat :=
  (oaScanAux startIdx allowIncomplete true tokens 1 ⟨0, 0, 0⟩ 0 []).headD 0

/-- Return the positions of all complete accessor headers in token order. -/
def oaScanAll (tokens : List Nat) : List Nat :=
  oaScanAux 1 false false tokens 1 ⟨0, 0, 0⟩ 0 []

end ParserProofs

namespace ParserProofs

inductive ObjectLiteralPropertySuffix where
  | accessors (position : Nat)
  | delegate (position : Nat)
  deriving Repr, DecidableEq

structure ObjectLiteralPropertyPlan where
  declarationPosition : Nat := 0
  useDeclarationBuilder : Bool := false
  suffixCandidates : List ObjectLiteralPropertySuffix := []
  deriving Repr, DecidableEq

private def objectPropertyDeclaration : List Nat → Nat → Bool → Option (Nat × Bool × List Nat)
  | [], _, _ => none
  | token :: rest, position, hasAnnotation =>
    let kind := token % 256
    if kind == 16 then some (position, hasAnnotation, rest)
    else objectPropertyDeclaration rest (position + 1) (hasAnnotation || kind == 15)

private def hasObjectPropertyReceiver : List Nat → OADepth → Nat → Bool
  | [], _, _ => false
  | token :: rest, depth, angle =>
    let kind := token % 256
    if depth.isTop && angle == 0 && kind == 19 then true
    else if depth.isTop && angle == 0 &&
      (kind == 20 || kind == 7 || kind == 21 || kind == 1 || kind == 2) then false
    else
      let angle := if kind == 17 then angle + 1 else if kind == 18 then angle - 1 else angle
      hasObjectPropertyReceiver rest (depth.track token) angle

private def objectPropertyDelegate : List Nat → Nat → OADepth → Option Nat
  | [], _, _ => none
  | token :: rest, position, depth =>
    let kind := token % 256
    if depth.isTop && kind == 21 then some position
    else if depth.isTop && kind == 7 then none
    else objectPropertyDelegate rest (position + 1) (depth.track token)

/-- Uses the object accessor word encoding. Additional classes are 15: `@`,
    16: `val`/`var`, 17: `<`, 18: `>`, 19: `.`/`?.`, 20: `:`, 21: `by`.
    Positions are one-based, with zero representing a missing token. -/
def planObjectLiteralProperty (tokens : List Nat) : ObjectLiteralPropertyPlan :=
  match objectPropertyDeclaration tokens 1 false with
  | none => {}
  | some (position, hasAnnotation, header) =>
    let initialDepth : OADepth := ⟨0, 0, 0⟩
    let hasTypeParameters := header.headD 0 % 256 == 17
    if hasAnnotation || hasTypeParameters || hasObjectPropertyReceiver header initialDepth 0 then
      { declarationPosition := position, useDeclarationBuilder := true }
    else
      let accessors := (oaScanAll tokens).map ObjectLiteralPropertySuffix.accessors
      let delegate := (objectPropertyDelegate tokens 1 initialDepth).toList.map ObjectLiteralPropertySuffix.delegate
      { declarationPosition := position, suffixCandidates := accessors ++ delegate }

end ParserProofs
