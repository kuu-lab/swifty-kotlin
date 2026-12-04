import Init.Omega

set_option warningAsError true

namespace ParserProofs.LinkerArgumentTokenize

def ltBackslash : UInt8 := 0x5C
def ltSingleQuoteByte : UInt8 := 0x27
def ltDoubleQuoteByte : UInt8 := 0x22
def ltNoQuote : Nat := 0
def ltDoubleQuoteState : Nat := 1
def ltSingleQuoteState : Nat := 2

structure LTState where
  tokens : List (List UInt8)
  current : List UInt8
  quote : Nat
  escaped : Bool
  started : Bool
  deriving Repr, DecidableEq

def ltInitial : LTState := ⟨[], [], ltNoQuote, false, false⟩

def ltIsWhitespace (byte : UInt8) : Bool :=
  byte.toNat == 32 || (byte.toNat >= 9 && byte.toNat <= 13)

def ltStep (state : LTState) (byte : UInt8) : LTState :=
  if state.escaped then
    { state with current := byte :: state.current, escaped := false }
  else if byte == ltBackslash && state.quote != ltSingleQuoteState then
    { state with escaped := true, started := true }
  else if state.quote != ltNoQuote then
    if (state.quote == ltDoubleQuoteState && byte == ltDoubleQuoteByte) ||
       (state.quote == ltSingleQuoteState && byte == ltSingleQuoteByte) then
      { state with quote := ltNoQuote }
    else
      { state with current := byte :: state.current }
  else if byte == ltDoubleQuoteByte then
    { state with quote := ltDoubleQuoteState, started := true }
  else if byte == ltSingleQuoteByte then
    { state with quote := ltSingleQuoteState, started := true }
  else if ltIsWhitespace byte then
    if state.started then
      { state with tokens := state.current.reverse :: state.tokens, current := [], started := false }
    else
      state
  else
    { state with current := byte :: state.current, started := true }

def ltScan : List UInt8 → LTState → LTState
  | [], state => state
  | byte :: rest, state => ltScan rest (ltStep state byte)

def ltFinish (state : LTState) : Option (List (List UInt8)) :=
  if state.quote != ltNoQuote || state.escaped then
    none
  else
    let tokens :=
      if state.started then
        state.current.reverse :: state.tokens
      else
        state.tokens
    some tokens.reverse

def ltTokenize (bytes : List UInt8) : Option (List (List UInt8)) :=
  ltFinish (ltScan bytes ltInitial)

def ltLE32 (value : Nat) : List UInt8 :=
  [UInt8.ofNat value, UInt8.ofNat (value / 256), UInt8.ofNat (value / 65536), UInt8.ofNat (value / 16777216)]

def ltEncodeToken (bytes : List UInt8) : List UInt8 :=
  ltLE32 bytes.length ++ bytes

def ltEncodeSuccess (tokens : List (List UInt8)) : List UInt8 :=
  [1] ++ ltLE32 tokens.length ++ tokens.flatMap ltEncodeToken

def ltEncodeResult : Option (List (List UInt8)) → List UInt8
  | some tokens => ltEncodeSuccess tokens
  | none => [0]

private def ltBytes (text : String) : List UInt8 := text.toUTF8.toList

theorem ltTerminal_rejects_open_quote (state : LTState) (h : state.quote ≠ ltNoQuote) :
    ltFinish state = none := by
  simp [ltFinish, h]

theorem ltTerminal_rejects_trailing_escape (state : LTState) (h : state.escaped = true) :
    ltFinish state = none := by
  simp [ltFinish, h]

theorem ltTerminal_accepts_closed_unescaped (state : LTState)
    (quoteClosed : state.quote = ltNoQuote) (notEscaped : state.escaped = false) :
    (ltFinish state).isSome := by
  simp [ltFinish, quoteClosed, notEscaped]

theorem ltWhitespace_splits_only_outside_quotes :
    ltTokenize (ltBytes "a b") = some [ltBytes "a", ltBytes "b"] ∧
    ltTokenize (ltBytes "'a b'") = some [ltBytes "a b"] ∧
    ltTokenize (ltBytes "\"a b\"") = some [ltBytes "a b"] := by
  native_decide

theorem ltEmpty_and_adjacent_quotes_are_preserved :
    ltTokenize (ltBytes "''") = some [[]] ∧
    ltTokenize (ltBytes "\"\"") = some [[]] ∧
    ltTokenize (ltBytes "'a'\"b\"") = some [ltBytes "ab"] := by
  native_decide

theorem ltBackslash_state_dependence :
    ltTokenize (ltBytes "'\\x'") = some [ltBytes "\\x"] ∧
    ltTokenize (ltBytes "\"\\x\"") = some [ltBytes "x"] ∧
    ltTokenize (ltBytes "\\x") = some [ltBytes "x"] := by
  native_decide

theorem ltTerminal_error_examples :
    ltTokenize (ltBytes "'unfinished") = none ∧
    ltTokenize (ltBytes "\"unfinished") = none ∧
    ltTokenize (ltBytes "unfinished\\") = none := by
  native_decide

end ParserProofs.LinkerArgumentTokenize
