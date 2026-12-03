/-!
KUU-4784: Lean port of the anonymous-function literal start lookahead.

Token bits: 0 `fun`, 1 `(`, 2 `)`, 3 `[`, 4 `]`, 5 `<`, 6 `>`, 7 `.`,
8 `?.`, 9 `{`, 10 `}`, 11 `;`, 12 `=`;
bit 13 marks identifier-like tokens and bit 14 marks `?`.
The input suffix starts at the candidate token. The output is a Boolean
acceptance decision; AST construction remains in Swift.
-/
namespace ParserProofs

def afBit (word bit : Nat) : Bool :=
  (word / (2 ^ bit)) % 2 == 1

def afFun (w : Nat) : Bool := afBit w 0
def afLParen (w : Nat) : Bool := afBit w 1
def afRParen (w : Nat) : Bool := afBit w 2
def afLBracket (w : Nat) : Bool := afBit w 3
def afRBracket (w : Nat) : Bool := afBit w 4
def afLessThan (w : Nat) : Bool := afBit w 5
def afGreaterThan (w : Nat) : Bool := afBit w 6
def afDot (w : Nat) : Bool := afBit w 7
def afQuestionDot (w : Nat) : Bool := afBit w 8
def afLBrace (w : Nat) : Bool := afBit w 9
def afRBrace (w : Nat) : Bool := afBit w 10
def afSemicolon (w : Nat) : Bool := afBit w 11
def afAssign (w : Nat) : Bool := afBit w 12
def afIdentifierLike (w : Nat) : Bool := afBit w 13
def afQuestion (w : Nat) : Bool := afBit w 14

def afSkipParensSuffix : List Nat → Nat → Nat → Option (List Nat)
  | [], _, _ => none
  | _, _, 0 => none
  | w :: rest, depth, fuel + 1 =>
    if afLParen w then
      afSkipParensSuffix rest (depth + 1) fuel
    else if afRParen w then
      if depth <= 1 then some rest else afSkipParensSuffix rest (depth - 1) fuel
    else if depth == 0 then
      some rest
    else
      afSkipParensSuffix rest depth fuel

/-- Whether a parenthesized receiver ending in `.`/`?.` is followed by a
    declaration name. This matches the existing parser-side Lean lookahead. -/
def afParenthesizedReceiverHasName (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: _ =>
    if !afLParen first then false
    else
      match afSkipParensSuffix suffix 0 4096 with
      | none => false
      | some afterClose =>
        let afterNullable :=
          match afterClose with
          | w :: rest => if afQuestion w then rest else afterClose
          | [] => []
        match afterNullable with
        | separator :: next :: _ =>
          (afDot separator || afQuestionDot separator) && afIdentifierLike next
        | _ => false

def afPreviousAllowsParameterList (prev? : Option Nat) (currentSuffix : List Nat) : Bool :=
  match prev? with
  | some prev =>
    if afFun prev || afGreaterThan prev then !afParenthesizedReceiverHasName currentSuffix
    else afDot prev || afQuestionDot prev
  | none => false

/-- Exact delimiter scan, including Swift/Lean's signed depth behaviour for
    unmatched closing delimiters and the parser-side fuel bound. -/
def afScanAfterFun : List Nat → Int → Option Nat → Nat → Bool
  | [], _, _, _ => false
  | _, _, _, 0 => false
  | w :: rest, depth, prev?, fuel + 1 =>
    if afLParen w then
      if depth == 0 then
        afPreviousAllowsParameterList prev? (w :: rest)
      else
        afScanAfterFun rest (depth + 1) (some w) fuel
    else if afRParen w then
      afScanAfterFun rest (depth - 1) (some w) fuel
    else if afLBracket w || afLessThan w then
      afScanAfterFun rest (depth + 1) (some w) fuel
    else if afRBracket w || afGreaterThan w then
      afScanAfterFun rest (depth - 1) (some w) fuel
    else if (afLBrace w || afRBrace w || afSemicolon w || afAssign w) && depth == 0 then
      false
    else
      afScanAfterFun rest depth (some w) fuel

/-- Full `isAnonymousFunctionLiteralStart` decision, aligned with the
    parser-side `anonymousFunctionAt` lookahead. -/
def afStartsAnonymousFunction (suffix : List Nat) : Bool :=
  match suffix with
  | [] => false
  | first :: rest =>
    if !afFun first then false
    else afScanAfterFun rest 0 (some first) 199

theorem af_empty_rejected : afStartsAnonymousFunction [] = false := by
  simp [afStartsAnonymousFunction]

theorem af_immediate_parameter_list_accepted :
    afStartsAnonymousFunction [2 ^ 0, 2 ^ 1] = true := by
  native_decide

theorem af_unmatched_closer_does_not_reset_signed_depth :
    afStartsAnonymousFunction [2 ^ 0, 2 ^ 2, 2 ^ 6, 2 ^ 1] = false := by
  native_decide

end ParserProofs
