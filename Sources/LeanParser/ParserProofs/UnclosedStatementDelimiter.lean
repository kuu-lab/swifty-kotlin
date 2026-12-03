/-
KUU-4773: Lean model of the statement-delimiter depth scan used before
joining AST statement groups across a newline.

Per-token input words are single-bit tags:
  1 `(`, 2 `)`, 4 `[`, 8 `]`, 16 `{`, 32 `}`,
  64 template-expr-start, 128 template-expr-end,
  256 `<`, 512 `>`, 0 anything else.
Angle depths are decoded explicitly but deliberately do not participate in
the final unclosed-delimiter answer.
-/
namespace ParserProofs

inductive USDToken where
  | lParen | rParen | lBracket | rBracket | lBrace | rBrace
  | templateStart | templateEnd | lessThan | greaterThan | other
deriving Repr, DecidableEq

def usdLParen : Nat := 1
def usdRParen : Nat := 2
def usdLBracket : Nat := 4
def usdRBracket : Nat := 8
def usdLBrace : Nat := 16
def usdRBrace : Nat := 32
def usdTemplateStart : Nat := 64
def usdTemplateEnd : Nat := 128
def usdLessThan : Nat := 256
def usdGreaterThan : Nat := 512

def usdDecode (word : Nat) : USDToken :=
  if word == usdLParen then .lParen
  else if word == usdRParen then .rParen
  else if word == usdLBracket then .lBracket
  else if word == usdRBracket then .rBracket
  else if word == usdLBrace then .lBrace
  else if word == usdRBrace then .rBrace
  else if word == usdTemplateStart then .templateStart
  else if word == usdTemplateEnd then .templateEnd
  else if word == usdLessThan then .lessThan
  else if word == usdGreaterThan then .greaterThan
  else .other

structure USDState where
  paren : Nat
  bracket : Nat
  brace : Nat
  template : Nat
deriving Repr, DecidableEq

def USDState.zero : USDState := ⟨0, 0, 0, 0⟩

def usdStep (state : USDState) : USDToken → USDState
  | .lParen => { state with paren := state.paren + 1 }
  | .rParen => { state with paren := state.paren - 1 }
  | .lBracket => { state with bracket := state.bracket + 1 }
  | .rBracket => { state with bracket := state.bracket - 1 }
  | .lBrace => { state with brace := state.brace + 1 }
  | .rBrace => { state with brace := state.brace - 1 }
  | .templateStart => { state with template := state.template + 1 }
  | .templateEnd => { state with template := state.template - 1 }
  | .lessThan | .greaterThan | .other => state

def USDState.hasUnclosed (state : USDState) : Bool :=
  state.paren > 0 || state.bracket > 0 || state.brace > 0 || state.template > 0

def usdScanTokens (tokens : List USDToken) : Bool :=
  (tokens.foldl usdStep USDState.zero).hasUnclosed

def usdScanWords (words : List Nat) : Bool :=
  usdScanTokens (words.map usdDecode)

theorem usd_balanced_delimiters_close :
    usdScanWords [usdLParen, usdLBracket, usdRBracket, usdRParen] = false := by
  native_decide

theorem usd_unclosed_paren_is_detected :
    usdScanWords [usdLParen, 0] = true := by
  native_decide

theorem usd_unclosed_bracket_is_detected :
    usdScanWords [usdLBracket, 0] = true := by
  native_decide

theorem usd_unclosed_brace_is_detected :
    usdScanWords [usdLBrace, 0] = true := by
  native_decide

theorem usd_unclosed_template_is_detected :
    usdScanWords [usdTemplateStart, 0] = true := by
  native_decide

theorem usd_closed_template_is_not_unclosed :
    usdScanWords [usdTemplateStart, 0, usdTemplateEnd] = false := by
  native_decide

theorem usd_extra_closers_saturate_at_zero :
    usdScanWords [usdRParen, usdRBracket, usdRBrace, usdTemplateEnd] = false := by
  native_decide

theorem usd_angle_brackets_do_not_affect_result :
    usdScanWords [usdLessThan, 0, usdGreaterThan, usdGreaterThan] = false := by
  native_decide

theorem usd_angle_brackets_do_not_hide_real_delimiters :
    usdScanWords [usdLessThan, usdLParen, usdGreaterThan] = true := by
  native_decide

end ParserProofs
