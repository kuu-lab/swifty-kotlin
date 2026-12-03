/-
KUU-4775: Lean port of `BuildASTPhase.canAcceptTrailingLambda`.

Per-token input bits:
  0 `(`, 1 `)`, 2 `[`, 3 `]`, 4 `{`, 5 `}`, 6 `<`, 7 `>`,
  8 identifier-like (identifier, backticked identifier, or soft keyword),
  9 `val`, 10 `var`, 11 `object`, 12 `fun`, 13 `class`, 14 `interface`,
  15 `try`, 16 `do`, 17 `when`, 18 `suspend`, 19 soft keyword `init`

The scans mirror the previous Swift implementation: forward depth is the
bracket/brace/paren part of BracketDepth, while call suffixes and named type
arguments are recognized by scanning backward with saturating depth.
-/
namespace ParserProofs

def tlaBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def tlaLParen (w : Nat) : Bool := tlaBit w 0
def tlaRParen (w : Nat) : Bool := tlaBit w 1
def tlaLBracket (w : Nat) : Bool := tlaBit w 2
def tlaRBracket (w : Nat) : Bool := tlaBit w 3
def tlaLBrace (w : Nat) : Bool := tlaBit w 4
def tlaRBrace (w : Nat) : Bool := tlaBit w 5
def tlaLessThan (w : Nat) : Bool := tlaBit w 6
def tlaGreaterThan (w : Nat) : Bool := tlaBit w 7
def tlaIdentifierLike (w : Nat) : Bool := tlaBit w 8
def tlaVal (w : Nat) : Bool := tlaBit w 9
def tlaVar (w : Nat) : Bool := tlaBit w 10
def tlaObject (w : Nat) : Bool := tlaBit w 11
def tlaFun (w : Nat) : Bool := tlaBit w 12
def tlaClass (w : Nat) : Bool := tlaBit w 13
def tlaInterface (w : Nat) : Bool := tlaBit w 14
def tlaTry (w : Nat) : Bool := tlaBit w 15
def tlaDo (w : Nat) : Bool := tlaBit w 16
def tlaWhen (w : Nat) : Bool := tlaBit w 17
def tlaSuspend (w : Nat) : Bool := tlaBit w 18
def tlaInit (w : Nat) : Bool := tlaBit w 19

structure TLAForwardState where
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  sawLocalProperty : Bool := false
  awaitsObjectBody : Bool := false
  awaitsBracedBody : Bool := false
deriving Repr, DecidableEq

def TLAForwardState.atTopLevel (s : TLAForwardState) : Bool :=
  s.paren == 0 && s.bracket == 0 && s.brace == 0

def TLAForwardState.trackDepth (s : TLAForwardState) (w : Nat) : TLAForwardState :=
  let s := if tlaLParen w then { s with paren := s.paren + 1 } else s
  let s := if tlaRParen w then { s with paren := s.paren - 1 } else s
  let s := if tlaLBracket w then { s with bracket := s.bracket + 1 } else s
  let s := if tlaRBracket w then { s with bracket := s.bracket - 1 } else s
  let s := if tlaLBrace w then { s with brace := s.brace + 1 } else s
  if tlaRBrace w then { s with brace := s.brace - 1 } else s

def TLAForwardState.note (s : TLAForwardState) (w : Nat) : TLAForwardState :=
  let topLevel := s.atTopLevel
  let s := if topLevel && (tlaVal w || tlaVar w) then { s with sawLocalProperty := true } else s
  let s :=
    if topLevel && tlaObject w then { s with awaitsObjectBody := true }
    else if topLevel && tlaLBrace w then { s with awaitsObjectBody := false }
    else s
  let s :=
    if topLevel && (tlaFun w || tlaObject w || tlaClass w || tlaInterface w) then
      { s with awaitsBracedBody := true }
    else if topLevel && tlaLBrace w then
      { s with awaitsBracedBody := false }
    else s
  s.trackDepth w

def tlaForwardScan : List Nat → TLAForwardState → TLAForwardState
  | [], s => s
  | w :: rest, s => tlaForwardScan rest (s.note w)

def tlaForward (words : List Nat) : TLAForwardState :=
  tlaForwardScan words {}

def tlaLocalPropertyEndingWithName (words : List Nat) : Bool :=
  let state := tlaForward words
  match words.getLast? with
  | some last =>
    state.sawLocalProperty && !state.awaitsObjectBody && tlaIdentifierLike last
  | none => false

def tlaPendingBracedBodyHeader (words : List Nat) : Bool :=
  (tlaForward words).awaitsBracedBody

def tlaCallReceiverPrefix (w : Nat) : Bool :=
  tlaIdentifierLike w || tlaRParen w || tlaRBracket w || tlaRBrace w || tlaGreaterThan w

/-- Input is reversed, so the token preceding a candidate opening paren is the
    next list element. -/
def tlaCallSuffixRev : List Nat → Nat → Bool
  | [], _ => false
  | w :: rest, depth =>
    let nextDepth :=
      if tlaRParen w then depth + 1
      else if tlaLParen w then depth - 1
      else depth
    if tlaLParen w && nextDepth == 0 then
      match rest with
      | previous :: _ => tlaCallReceiverPrefix previous
      | [] => false
    else
      tlaCallSuffixRev rest nextDepth

def tlaEndsWithCallArgumentList (words : List Nat) : Bool :=
  tlaCallSuffixRev words.reverse 0

def tlaTypeArgumentReceiverPrefix (w : Nat) : Bool :=
  tlaIdentifierLike w || tlaGreaterThan w

/-- Input is reversed, matching the backward Swift scan. -/
def tlaTypeArgumentsRev : List Nat → Nat → Bool
  | [], _ => false
  | w :: rest, depth =>
    let nextDepth :=
      if tlaGreaterThan w then depth + 1
      else if tlaLessThan w then depth - 1
      else depth
    if tlaLessThan w && nextDepth == 0 then
      match rest with
      | previous :: _ => tlaTypeArgumentReceiverPrefix previous
      | [] => false
    else
      tlaTypeArgumentsRev rest nextDepth

def tlaEndsWithNameTypeArguments (words : List Nat) : Bool :=
  tlaTypeArgumentsRev words.reverse 0

def tlaDirectTrailingKeyword (w : Nat) : Bool :=
  tlaTry w || tlaDo w || tlaWhen w || tlaSuspend w || tlaInit w

def tlaAccept (words : List Nat) : Bool :=
  if tlaLocalPropertyEndingWithName words then false
  else match words.getLast? with
  | none => false
  | some last =>
    if tlaPendingBracedBodyHeader words then true
    else if tlaRParen last then tlaEndsWithCallArgumentList words
    else if tlaGreaterThan last then tlaEndsWithNameTypeArguments words
    else tlaDirectTrailingKeyword last

theorem tla_empty_rejected : tlaAccept [] = false := by
  simp [tlaAccept]

theorem tla_local_property_priority (words : List Nat)
    (h : tlaLocalPropertyEndingWithName words) :
    tlaAccept words = false := by
  simp [tlaAccept, h]

theorem tla_pending_header_accepts (words : List Nat) (last : Nat)
    (hlocal : ¬tlaLocalPropertyEndingWithName words)
    (hlast : words.getLast? = some last)
    (hpending : tlaPendingBracedBodyHeader words) :
    tlaAccept words = true := by
  simp [tlaAccept, hlocal, hlast, hpending]

theorem tla_direct_keyword_accepts (words : List Nat) (last : Nat)
    (hlocal : ¬tlaLocalPropertyEndingWithName words)
    (hlast : words.getLast? = some last)
    (hpending : ¬tlaPendingBracedBodyHeader words)
    (hrparen : ¬tlaRParen last)
    (hgreater : ¬tlaGreaterThan last)
    (hkeyword : tlaDirectTrailingKeyword last) :
    tlaAccept words = true := by
  simp [tlaAccept, hlocal, hlast, hpending, hrparen, hgreater, hkeyword]

end ParserProofs
