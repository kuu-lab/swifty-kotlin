/-!
KUU-4783: Lean port of the `when` branch-header lookahead.

Input token words are bitsets. Bits 0–35 are token classes:
0 `(`, 1 `)`, 2 `[`, 3 `]`, 4 `{`, 5 `}`, 6 template start, 7 template end,
8 `;`, 9 `->`, 10 `,`, 11 `.`, 12 `?.`, 13 `::`, 14 `!`, 15 `!!`,
16 `?`, 17 `??`, 18 `?:`, 19 assignment family, 20 arithmetic operator,
21 equality operator, 22 `<`, 23 `<=`, 24 `>`, 25 `>=`, 26 `&&`/`||`,
27 range operator, 28 `:`, 29 `@`, 30 `#`, 31 `is`, 32 `in`, 33 `as`,
34 `else`, 35 `if`.
Bits 36–39 are orthogonal facts: identifier, `downTo`/`step` identifier,
`canStartExpression`, leading newline.
-/
namespace ParserProofs

def whBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def whLParen (w : Nat) : Bool := whBit w 0
def whRParen (w : Nat) : Bool := whBit w 1
def whLBracket (w : Nat) : Bool := whBit w 2
def whRBracket (w : Nat) : Bool := whBit w 3
def whLBrace (w : Nat) : Bool := whBit w 4
def whRBrace (w : Nat) : Bool := whBit w 5
def whTemplateStart (w : Nat) : Bool := whBit w 6
def whTemplateEnd (w : Nat) : Bool := whBit w 7
def whSemicolon (w : Nat) : Bool := whBit w 8
def whArrow (w : Nat) : Bool := whBit w 9
def whComma (w : Nat) : Bool := whBit w 10
def whDot (w : Nat) : Bool := whBit w 11
def whQuestionDot (w : Nat) : Bool := whBit w 12
def whDoubleColon (w : Nat) : Bool := whBit w 13
def whBang (w : Nat) : Bool := whBit w 14
def whBangBang (w : Nat) : Bool := whBit w 15
def whQuestion (w : Nat) : Bool := whBit w 16
def whQuestionQuestion (w : Nat) : Bool := whBit w 17
def whQuestionColon (w : Nat) : Bool := whBit w 18
def whAssignFamily (w : Nat) : Bool := whBit w 19
def whArithmeticOperator (w : Nat) : Bool := whBit w 20
def whEqualityOperator (w : Nat) : Bool := whBit w 21
def whLessThan (w : Nat) : Bool := whBit w 22
def whLessOrEqual (w : Nat) : Bool := whBit w 23
def whGreaterThan (w : Nat) : Bool := whBit w 24
def whGreaterOrEqual (w : Nat) : Bool := whBit w 25
def whBooleanOperator (w : Nat) : Bool := whBit w 26
def whRangeOperator (w : Nat) : Bool := whBit w 27
def whColon (w : Nat) : Bool := whBit w 28
def whAt (w : Nat) : Bool := whBit w 29
def whHash (w : Nat) : Bool := whBit w 30
def whIs (w : Nat) : Bool := whBit w 31
def whIn (w : Nat) : Bool := whBit w 32
def whAs (w : Nat) : Bool := whBit w 33
def whElse (w : Nat) : Bool := whBit w 34
def whIf (w : Nat) : Bool := whBit w 35
def whIdentifier (w : Nat) : Bool := whBit w 36
def whDownToOrStep (w : Nat) : Bool := whBit w 37
def whCanStartExpression (w : Nat) : Bool := whBit w 38
def whLeadingNewline (w : Nat) : Bool := whBit w 39

structure WHDepth where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
deriving Repr, DecidableEq

def WHDepth.zero : WHDepth := {}

def WHDepth.atTopLevel (depth : WHDepth) : Bool :=
  depth.paren == 0 && depth.bracket == 0 && depth.brace == 0 && depth.template == 0

def WHDepth.track (depth : WHDepth) (w : Nat) : WHDepth :=
  let depth := if whLParen w then { depth with paren := depth.paren + 1 } else depth
  let depth := if whRParen w then { depth with paren := depth.paren - 1 } else depth
  let depth := if whLBracket w then { depth with bracket := depth.bracket + 1 } else depth
  let depth := if whRBracket w then { depth with bracket := depth.bracket - 1 } else depth
  let depth := if whLBrace w then { depth with brace := depth.brace + 1 } else depth
  let depth := if whRBrace w then { depth with brace := depth.brace - 1 } else depth
  let depth := if whTemplateStart w then { depth with template := depth.template + 1 } else depth
  if whTemplateEnd w then { depth with template := depth.template - 1 } else depth

def whHeaderCannotEndCondition (w : Nat) : Bool :=
  whComma w || whArrow w || whLParen w || whLBracket w || whLBrace w ||
    whDot w || whQuestionDot w || whDoubleColon w || whBang w || whBangBang w ||
    whQuestion w || whQuestionQuestion w || whQuestionColon w || whAssignFamily w ||
    whArithmeticOperator w || whEqualityOperator w || whLessThan w || whLessOrEqual w ||
    whGreaterThan w || whGreaterOrEqual w || whBooleanOperator w || whRangeOperator w ||
    whColon w || whAt w || whHash w || whIs w || whIn w || whAs w || whElse w

def whHeaderTokenCanEndCondition (w : Nat) : Bool :=
  !whHeaderCannotEndCondition w

def whHeaderInfixOperator (w : Nat) : Bool :=
  whArithmeticOperator w || whEqualityOperator w || whLessThan w || whLessOrEqual w ||
    whGreaterThan w || whGreaterOrEqual w || whBooleanOperator w || whQuestionColon w ||
    whRangeOperator w || (whIdentifier w && whDownToOrStep w)

def whHeaderContinuesAcrossLineBreak (token previous : Nat) (next? : Option Nat) : Bool :=
  if !whHeaderTokenCanEndCondition previous then true
  else if whComma token || whArrow token || whDot token || whQuestionDot token ||
      whBangBang token || whLParen token || whLBracket token || whLBrace token ||
      whIs token || whIn token || whAs token then true
  else if whBang token then
    match next? with
    | some next => whIs next || whIn next
    | none => false
  else
    whHeaderInfixOperator token

/-- Forward branch-header scan. `previous?` is the preceding candidate token. -/
def whScanBranchHeader : List Nat → Option Nat → WHDepth → Bool → Bool → Bool
  | [], _, _, _, _ => false
  | w :: rest, previous?, depth, sawToken, sawIf =>
    if depth.atTopLevel then
      let newlineDisqualifies :=
        match previous? with
        | none => false
        | some previous =>
          sawToken && whLeadingNewline w && !sawIf && !whIf w &&
            !whHeaderContinuesAcrossLineBreak w previous rest.head?
      if newlineDisqualifies then false
      else if whArrow w then sawToken
      else if whSemicolon w || whRBrace w then false
      else whScanBranchHeader rest (some w) (depth.track w) true (sawIf || whIf w)
    else
      whScanBranchHeader rest (some w) (depth.track w) true sawIf

def whGuardedTrack (depth : WHDepth) (w : Nat) : Option WHDepth :=
  if whRParen w && depth.paren == 0 then none
  else if whRBracket w && depth.bracket == 0 then none
  else if whRBrace w && depth.brace == 0 then none
  else some (depth.track w)

/-- Forward scan for the guard in `else if <guard> ->`. -/
def whGuardedElseReachesArrow : List Nat → WHDepth → Bool
  | [], _ => false
  | w :: rest, depth =>
    if depth.atTopLevel then
      if whArrow w then true
      else if whElse w || whSemicolon w || whRBrace w then false
      else
        match whGuardedTrack depth w with
        | some nextDepth => whGuardedElseReachesArrow rest nextDepth
        | none => false
    else
      match whGuardedTrack depth w with
      | some nextDepth => whGuardedElseReachesArrow rest nextDepth
      | none => false

/-- Full `startsWhenBranchHeader` decision for a token suffix. -/
def whStartsBranchHeader (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: rest =>
    if whElse first then
      match rest with
      | [] => false
      | next :: guardRest =>
        if whArrow next then true
        else if whIf next then whGuardedElseReachesArrow guardRest WHDepth.zero
        else false
    else if whIs first || whIn first || whAt first || whCanStartExpression first then
      whScanBranchHeader suffix none WHDepth.zero false false
    else
      false

theorem wh_empty_suffix_is_not_header : whStartsBranchHeader [] = false := by
  simp [whStartsBranchHeader]

theorem wh_else_arrow_is_header :
    whStartsBranchHeader [2 ^ 34, 2 ^ 9] = true := by
  native_decide

theorem wh_nested_arrow_is_not_header_stop :
    whStartsBranchHeader [2 ^ 0 + 2 ^ 38, 2 ^ 9, 2 ^ 1] = false := by
  native_decide

end ParserProofs
