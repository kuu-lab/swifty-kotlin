/-
KUU-4780: Lean port of the `when` branch-body end scan.

Input is the token suffix beginning at the branch body start. Per-token bits:
  0 `(`, 1 `)`, 2 `[`, 3 `]`, 4 `{`, 5 `}`, 6 template start,
  7 template end, 8 `;`, 9 `->`, 10 `,`, 11 `<`, 12 `>`, 13 `.`,
  14 `?.`, 15 `::`, 16 `!`, 17 `!!`, 18 `?`, 19 `??`, 20 `?:`,
  21 assignment family, 22 `+`, 23 `-`, 24 `*`, 25 `/`, 26 `%`,
  27 infix symbol that may continue a header after a newline,
  28 symbol that cannot end a branch body expression,
  29 token that may be part of a type name,
  30 `else`, 31 `if`, 32 `is`, 33 `in`, 34 `as`,
  35 identifier, 36 identifier `downTo`/`step`, 37 unused,
  38 leading newline, 39 `++`, 40 `--`, 41 `@`, 42 `#`,
  43 token that cannot end a when-header condition,
  44 literal/identifier-like expression starter,
  45 keyword expression starter, 46 contextual declaration-modifier keyword.

Swift supplies lexical facts and interner resolution; bracket state,
newline continuation, expression-start recognition, branch-header recognition,
type-argument closing, and final stop positions are decided here.
-/
namespace ParserProofs

def wbBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def wbLParen (w : Nat) : Bool := wbBit w 0
def wbRParen (w : Nat) : Bool := wbBit w 1
def wbLBracket (w : Nat) : Bool := wbBit w 2
def wbRBracket (w : Nat) : Bool := wbBit w 3
def wbLBrace (w : Nat) : Bool := wbBit w 4
def wbRBrace (w : Nat) : Bool := wbBit w 5
def wbTemplateStart (w : Nat) : Bool := wbBit w 6
def wbTemplateEnd (w : Nat) : Bool := wbBit w 7
def wbSemicolon (w : Nat) : Bool := wbBit w 8
def wbArrow (w : Nat) : Bool := wbBit w 9
def wbComma (w : Nat) : Bool := wbBit w 10
def wbLessThan (w : Nat) : Bool := wbBit w 11
def wbGreaterThan (w : Nat) : Bool := wbBit w 12
def wbDot (w : Nat) : Bool := wbBit w 13
def wbQuestionDot (w : Nat) : Bool := wbBit w 14
def wbDoubleColon (w : Nat) : Bool := wbBit w 15
def wbBang (w : Nat) : Bool := wbBit w 16
def wbBangBang (w : Nat) : Bool := wbBit w 17
def wbQuestion (w : Nat) : Bool := wbBit w 18
def wbQuestionQuestion (w : Nat) : Bool := wbBit w 19
def wbQuestionColon (w : Nat) : Bool := wbBit w 20
def wbAssignFamily (w : Nat) : Bool := wbBit w 21
def wbPlus (w : Nat) : Bool := wbBit w 22
def wbMinus (w : Nat) : Bool := wbBit w 23
def wbStar (w : Nat) : Bool := wbBit w 24
def wbSlash (w : Nat) : Bool := wbBit w 25
def wbPercent (w : Nat) : Bool := wbBit w 26
def wbHeaderInfixSymbol (w : Nat) : Bool := wbBit w 27
def wbBodyNonEndSymbol (w : Nat) : Bool := wbBit w 28
def wbTypeNamePart (w : Nat) : Bool := wbBit w 29
def wbElse (w : Nat) : Bool := wbBit w 30
def wbIf (w : Nat) : Bool := wbBit w 31
def wbIs (w : Nat) : Bool := wbBit w 32
def wbIn (w : Nat) : Bool := wbBit w 33
def wbAs (w : Nat) : Bool := wbBit w 34
def wbIdentifier (w : Nat) : Bool := wbBit w 35
def wbDownToOrStep (w : Nat) : Bool := wbBit w 36
def wbLeadingNewline (w : Nat) : Bool := wbBit w 38
def wbPlusPlus (w : Nat) : Bool := wbBit w 39
def wbMinusMinus (w : Nat) : Bool := wbBit w 40
def wbAt (w : Nat) : Bool := wbBit w 41
def wbHash (w : Nat) : Bool := wbBit w 42
def wbHeaderNonEnd (w : Nat) : Bool := wbBit w 43

def wbIdentifierLikeExpressionStarter (w : Nat) : Bool := wbBit w 44
def wbKeywordExpressionStarter (w : Nat) : Bool := wbBit w 45
def wbModifierKeywordStarter (w : Nat) : Bool := wbBit w 46

def wbCanStartExpression (w : Nat) : Bool :=
  wbIdentifierLikeExpressionStarter w || wbKeywordExpressionStarter w ||
    wbLParen w || wbLBrace w || wbLBracket w || wbMinus w || wbPlus w ||
    wbBang w || wbDoubleColon w || wbModifierKeywordStarter w

def wbAt? (words : List Nat) (index : Nat) : Option Nat := words[index]?

structure WBBDepth where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
deriving Repr, DecidableEq

def WBBDepth.zero : WBBDepth := {}

def WBBDepth.atTopLevel (s : WBBDepth) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def WBBDepth.atScanTopLevel (s : WBBDepth) : Bool :=
  s.atTopLevel && s.template == 0

def WBBDepth.track (s : WBBDepth) (w : Nat) : WBBDepth :=
  let s := if wbLParen w then { s with paren := s.paren + 1 } else s
  let s := if wbRParen w then { s with paren := s.paren - 1 } else s
  let s := if wbLBracket w then { s with bracket := s.bracket + 1 } else s
  let s := if wbRBracket w then { s with bracket := s.bracket - 1 } else s
  let s := if wbLBrace w then { s with brace := s.brace + 1 } else s
  let s := if wbRBrace w then { s with brace := s.brace - 1 } else s
  let s := if wbTemplateStart w then { s with template := s.template + 1 } else s
  if wbTemplateEnd w then { s with template := s.template - 1 } else s

def wbScanConsumedCount (bodyEnd : Int64) (tokens : List (Int64 × Nat)) : Nat :=
  go tokens .zero 0
where
  go : List (Int64 × Nat) → WBBDepth → Nat → Nat
    | [], _, consumed => consumed
    | (start, word) :: rest, depth, consumed =>
      if start < bodyEnd ||
          (!depth.atTopLevel && (wbRParen word || wbRBracket word || wbRBrace word)) then
        go rest (depth.track word) (consumed + 1)
      else
        consumed

theorem wbScanConsumedCount_le_length (bodyEnd : Int64) (tokens : List (Int64 × Nat)) :
    wbScanConsumedCount bodyEnd tokens ≤ tokens.length := by
  have bounded (remaining : List (Int64 × Nat)) (depth : WBBDepth) (consumed : Nat) :
      wbScanConsumedCount.go bodyEnd remaining depth consumed ≤ consumed + remaining.length := by
    induction remaining generalizing depth consumed with
    | nil => simp [wbScanConsumedCount.go]
    | cons token rest ih =>
      obtain ⟨start, word⟩ := token
      simp only [wbScanConsumedCount.go, List.length_cons]
      split
      · have next := ih (depth.track word) (consumed + 1)
        omega
      · omega
  simpa [wbScanConsumedCount] using bounded tokens .zero 0

/-- Reversed scan for a type-argument opening. On success returns the reversed
    tokens before that opening; those are exactly the input of the cast/check
    scan in the same backward order. -/
def wbTypeAngleRev : List Nat → Nat → Nat → Nat → Nat → Option (List Nat)
  | [], _, _, _, _ => none
  | w :: rest, angle, paren, bracket, brace =>
    let paren := if wbRParen w then paren + 1 else if wbLParen w then paren - 1 else paren
    let bracket := if wbRBracket w then bracket + 1 else if wbLBracket w then bracket - 1 else bracket
    let brace := if wbRBrace w then brace + 1 else if wbLBrace w then brace - 1 else brace
    if paren == 0 && bracket == 0 && brace == 0 then
      if wbGreaterThan w then
        wbTypeAngleRev rest (angle + 1) paren bracket brace
      else if wbLessThan w then
        let angle := angle - 1
        if angle == 0 then some rest else wbTypeAngleRev rest angle paren bracket brace
      else
        wbTypeAngleRev rest angle paren bracket brace
    else
      wbTypeAngleRev rest angle paren bracket brace

/-- The input is reversed and starts with the token immediately before the
    opening `<`. Swift's question-mark branch is unreachable because `?` is
    already classified as a type-name part; this scan preserves that contract. -/
def wbTypeNameCastOrCheckRev : List Nat → Bool
  | [] => false
  | first :: rest =>
    if !wbIdentifier first then false
    else
      let rec scan : List Nat → Bool
        | [] => false
        | [_] => false
        | w :: tail =>
          if wbTypeNamePart w then scan tail
          else wbAs w || wbIs w
      scan rest

/-- `before` is the reverse-order token prefix before the `>` being tested. -/
def wbIsClosingTypeArgument (before : List Nat) : Bool :=
  match wbTypeAngleRev before 1 0 0 0 with
  | some beforeOpen => wbTypeNameCastOrCheckRev beforeOpen
  | none => false

def wbCanEndNonDownTo (before : List Nat) (w : Nat) : Bool :=
  if wbBangBang w || wbPlusPlus w || wbMinusMinus w then true
  else if wbGreaterThan w then wbIsClosingTypeArgument before
  else if wbBodyNonEndSymbol w then false
  else if wbIs w || wbAs w || wbIn w || wbElse w then false
  else true

/-- Reversed consecutive `downTo`/`step` run. `none` means the run reached the
    body start; `some (w, before)` is the first preceding non-operator token
    together with the reverse-order tokens before it. -/
def wbDownToRunRev : List Nat → Nat → Nat × Option (Nat × List Nat)
  | [], count => (count, none)
  | w :: rest, count =>
    if wbDownToOrStep w then wbDownToRunRev rest (count + 1)
    else (count, some (w, rest))

/-- Decide whether the token at the head of the reverse-order consumed prefix
    can end the branch-body expression. -/
def wbCanEnd (scannedReverse : List Nat) : Bool :=
  match scannedReverse with
  | [] => false
  | w :: before =>
    if wbIdentifier w && wbDownToOrStep w then
      let run := wbDownToRunRev scannedReverse 0
      let baseCanEnd :=
        match run.2 with
        | none => false
        | some (base, beforeBase) => wbCanEndNonDownTo beforeBase base
      if run.1 % 2 == 1 then !baseCanEnd else baseCanEnd
    else
      wbCanEndNonDownTo before w

def wbHeaderTokenCanEndCondition (w : Nat) : Bool :=
  !wbHeaderNonEnd w

def wbHeaderInfixOperator (w : Nat) : Bool :=
  wbHeaderInfixSymbol w || wbDownToOrStep w

def wbHeaderContinuesAcrossLineBreak (token previous : Nat) (next? : Option Nat) : Bool :=
  if !wbHeaderTokenCanEndCondition previous then true
  else if wbComma token || wbArrow token || wbDot token || wbQuestionDot token ||
      wbBangBang token || wbLParen token || wbLBracket token || wbLBrace token ||
      wbIs token || wbIn token || wbAs token then true
  else if wbBang token then
    match next? with
    | some next => wbIs next || wbIn next
    | none => false
  else
    wbHeaderInfixOperator token

/-- Scan a candidate branch header. `scannedReverse` is the reverse-order
    prefix already consumed inside this candidate header. -/
def wbHeaderScanLoop : List Nat → WBBDepth → Bool → Bool → List Nat → Bool
  | [], _, _, _, _ => false
  | w :: rest, depth, sawToken, sawIf, scannedReverse =>
    if depth.atScanTopLevel then
      let newlineDisqualifies :=
        match scannedReverse with
        | [] => false
        | previous :: _ =>
          wbLeadingNewline w && !sawIf && !wbIf w &&
            !wbHeaderContinuesAcrossLineBreak w previous rest.head?
      if newlineDisqualifies then
        false
      else if wbArrow w then
        sawToken
      else if wbSemicolon w || wbRBrace w then
        false
      else
        wbHeaderScanLoop rest (depth.track w) true (sawIf || wbIf w) (w :: scannedReverse)
    else
      wbHeaderScanLoop rest (depth.track w) true sawIf (w :: scannedReverse)

def wbGuardedElseScan : List Nat → WBBDepth → Bool
  | [], _ => false
  | w :: rest, depth =>
    if depth.atScanTopLevel then
      if wbArrow w then true
      else if wbElse w || wbSemicolon w || wbRBrace w then false
      else if wbRParen w && depth.paren == 0 then false
      else if wbRBracket w && depth.bracket == 0 then false
      else if wbRBrace w && depth.brace == 0 then false
      else wbGuardedElseScan rest (depth.track w)
    else if wbRParen w && depth.paren == 0 then false
    else if wbRBracket w && depth.bracket == 0 then false
    else if wbRBrace w && depth.brace == 0 then false
    else wbGuardedElseScan rest (depth.track w)

def wbStartsBranchHeader (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: rest =>
    if wbElse first then
      match rest with
      | [] => false
      | next :: guardTail =>
        if wbArrow next then true
        else if wbIf next then wbGuardedElseScan guardTail WBBDepth.zero
        else false
    else if wbIs first || wbIn first || wbAt first || wbCanStartExpression first then
      wbHeaderScanLoop suffix WBBDepth.zero false false []
    else
      false

/-- Main forward scan. `scan` is the number of consumed tokens and
    `scannedReverse` is those consumed tokens in reverse order. -/
def wbScanLoop : List Nat → Nat → WBBDepth → List Nat → Nat
  | [], scan, _, _ => scan
  | w :: rest, scan, depth, scannedReverse =>
    if depth.atTopLevel then
      if wbSemicolon w || wbRBrace w then scan
      else if wbLeadingNewline w &&
          wbCanEnd scannedReverse && wbStartsBranchHeader (w :: rest) then scan
      else wbScanLoop rest (scan + 1) (depth.track w) (w :: scannedReverse)
    else
      wbScanLoop rest (scan + 1) (depth.track w) (w :: scannedReverse)

def wbScanBodyEnd (words : List Nat) : Nat :=
  wbScanLoop words 0 WBBDepth.zero []


/-- The scan never consumes more tokens than the supplied suffix. -/
theorem wbScanLoop_bounded (remaining : List Nat) (scan : Nat) (depth : WBBDepth) (scannedReverse : List Nat) :
    wbScanLoop remaining scan depth scannedReverse ≤ scan + remaining.length := by
  induction remaining generalizing scan depth scannedReverse with
  | nil => simp [wbScanLoop]
  | cons w rest ih =>
    unfold wbScanLoop
    have hlen : (w :: rest).length = rest.length + 1 := rfl
    split
    · split
      · omega
      · split
        · omega
        · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
          omega
    · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
      omega

theorem wbScanBodyEnd_bounded (words : List Nat) :
    wbScanBodyEnd words ≤ words.length := by
  have h := wbScanLoop_bounded words 0 WBBDepth.zero []
  simpa using h

/-- The scan is monotone in its absolute scan position: recursive calls only
    move forward, and every immediate stop returns the current position. -/
theorem wbScanLoop_at_least_scan (remaining : List Nat) (scan : Nat) (depth : WBBDepth) (scannedReverse : List Nat) :
    scan ≤ wbScanLoop remaining scan depth scannedReverse := by
  induction remaining generalizing scan depth scannedReverse with
  | nil => simp [wbScanLoop]
  | cons w rest ih =>
    unfold wbScanLoop
    split
    · split
      · omega
      · split
        · omega
        · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
          omega
    · have h := ih (scan + 1) (depth.track w) (w :: scannedReverse)
      omega


/-- A nonempty body whose first token is not an immediate delimiter consumes
    at least that first token; the migrated scan cannot make zero progress. -/
theorem wbScanBodyEnd_progress (w : Nat) (rest : List Nat)
    (hsemi : wbSemicolon w = false) (hrbrace : wbRBrace w = false) :
    1 ≤ wbScanBodyEnd (w :: rest) := by
  unfold wbScanBodyEnd wbScanLoop
  simp [WBBDepth.zero, WBBDepth.atTopLevel, wbCanEnd, hsemi, hrbrace]
  exact wbScanLoop_at_least_scan rest 1 (WBBDepth.zero.track w) [w]

theorem wb_empty_body_end : wbScanBodyEnd [] = 0 := by
  simp [wbScanBodyEnd, wbScanLoop]

theorem wb_semicolon_stops_at_start (rest : List Nat) (w : Nat)
    (h : wbSemicolon w) :
    wbScanBodyEnd (w :: rest) = 0 := by
  simp [wbScanBodyEnd, wbScanLoop, WBBDepth.zero, WBBDepth.atTopLevel, h]

theorem wb_rbrace_stops_at_start (rest : List Nat) (w : Nat)
    (h : wbRBrace w) :
    wbScanBodyEnd (w :: rest) = 0 := by
  simp [wbScanBodyEnd, wbScanLoop, WBBDepth.zero, WBBDepth.atTopLevel, h]

def wbArrowOnly : Nat := 512

theorem wb_guarded_else_arrow :
    wbGuardedElseScan [wbArrowOnly] WBBDepth.zero = true := by
  native_decide

end ParserProofs
