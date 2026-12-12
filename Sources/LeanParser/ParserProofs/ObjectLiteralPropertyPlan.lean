import ParserProofs.ObjectAccessorScan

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
