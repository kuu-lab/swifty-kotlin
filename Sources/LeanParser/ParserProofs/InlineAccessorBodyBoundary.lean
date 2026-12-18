import ParserProofs.ObjectAccessorScan

namespace ParserProofs.InlineAccessorBodyBoundary

/- ObjectAccessorScan classes, plus 21 for ':', 22 and 23 for '<' and '>',
   and 24 for member navigation ('.', '?.', '::'). -/
private def trackAngle (angle kind : Nat) : Nat :=
  match kind with
  | 22 => angle + 1
  | 23 => angle - 1
  | _ => angle

private def isBodyStart (kind : Nat) : Bool :=
  kind == 7 || kind == 8

private def bodyFollowsType : List Nat → OADepth → Nat → Bool
  | [], _, _ => false
  | kind :: rest, depth, angle =>
    if depth.isTop && angle == 0 && isBodyStart kind then true
    else bodyFollowsType rest (depth.track kind) (trackAngle angle kind)

def isAccessorHeader (kind : Nat) (rest : List Nat) : Bool :=
  match rest with
  | 5 :: afterOpen =>
    let afterClose :=
      if kind == 1 then
        if afterOpen.head? == some 6 then some afterOpen.tail else none
      else if kind == 2 then oaSkipParens 1 afterOpen
      else none
    match afterClose with
    | some (21 :: typeTokens) => bodyFollowsType typeTokens ⟨0, 0, 0⟩ 0
    | some (body :: _) => isBodyStart body
    | _ => false
  | _ => false

theorem getterWithParametersIsNotHeader (first : Nat) (rest : List Nat) (h : first ≠ 6) :
    isAccessorHeader 1 (5 :: first :: rest) = false := by
  simp [isAccessorHeader, h]

private def scan : List Nat → Nat → OADepth → Nat → Bool → Nat
  | [], _, _, _, _ => 0
  | kind :: rest, index, depth, angle, afterNavigation =>
    if (kind == 1 || kind == 2) && !afterNavigation && depth.isTop && angle == 0 && isAccessorHeader kind rest then index
    else scan rest (index + 1) (depth.track kind) (trackAngle angle kind) (kind == 24)

theorem scanSkipsMemberNavigationTarget (kind : Nat) (rest : List Nat) :
    scan (24 :: kind :: rest) index depth angle afterNavigation =
      scan rest (index + 1 + 1) ((depth.track 24).track kind)
        (trackAngle (trackAngle angle 24) kind) (kind == 24) := by
  simp [scan]

def find (tokens : List Nat) : Nat :=
  scan tokens 1 ⟨0, 0, 0⟩ 0 false

end ParserProofs.InlineAccessorBodyBoundary
