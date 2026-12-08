set_option warningAsError true

namespace ParserProofs.IntroducedAtVersion

inductive VToken where
  | number (digits : List UInt8)
  | qualifier (letters : List UInt8)
  deriving Repr, DecidableEq

structure ScanState where
  tokens : List VToken
  current : List UInt8
  currentIsNumber : Option Bool

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def normalizeNumber (digits : List UInt8) : List UInt8 :=
  let stripped := digits.dropWhile (· == 48)
  if stripped.isEmpty then [48] else stripped

def normalizeQualifier (letters : List UInt8) : List UInt8 :=
  if letters == asciiBytes "a" then asciiBytes "alpha"
  else if letters == asciiBytes "b" then asciiBytes "beta"
  else if letters == asciiBytes "m" then asciiBytes "milestone"
  else if letters == asciiBytes "cr" then asciiBytes "rc"
  else if letters == asciiBytes "ga" || letters == asciiBytes "final" || letters == asciiBytes "release" then []
  else letters

def flushCurrent (state : ScanState) : ScanState :=
  match state.currentIsNumber with
  | some true =>
    if state.current.isEmpty then ⟨state.tokens, [], none⟩
    else ⟨.number (normalizeNumber state.current.reverse) :: state.tokens, [], none⟩
  | some false =>
    if state.current.isEmpty then ⟨state.tokens, [], none⟩
    else ⟨.qualifier (normalizeQualifier state.current.reverse) :: state.tokens, [], none⟩
  | none => ⟨state.tokens, [], none⟩

def isDigit (byte : UInt8) : Bool := 48 ≤ byte.toNat && byte.toNat ≤ 57
def isAsciiLetter (byte : UInt8) : Bool :=
  (65 ≤ byte.toNat && byte.toNat ≤ 90) || (97 ≤ byte.toNat && byte.toNat ≤ 122)
def lowerAscii (byte : UInt8) : UInt8 :=
  if 65 ≤ byte.toNat && byte.toNat ≤ 90 then UInt8.ofNat (byte.toNat + 32) else byte

def scanStep (state : ScanState) (rawByte : UInt8) : ScanState :=
  let byte := lowerAscii rawByte
  if isDigit byte then
    match state.currentIsNumber with
    | some false => let flushed := flushCurrent state
      ⟨flushed.tokens, [byte], some true⟩
    | _ => ⟨state.tokens, byte :: state.current, some true⟩
  else if isAsciiLetter byte then
    match state.currentIsNumber with
    | some true => let flushed := flushCurrent state
      ⟨flushed.tokens, [byte], some false⟩
    | _ => ⟨state.tokens, byte :: state.current, some false⟩
  else
    flushCurrent state

def tokenize (bytes : List UInt8) : List VToken :=
  (flushCurrent (bytes.foldl scanStep ⟨[], [], none⟩)).tokens.reverse

def compareBytes : List UInt8 → List UInt8 → Int
  | [], [] => 0
  | [], _ :: _ => -1
  | _ :: _, [] => 1
  | x :: xs, y :: ys =>
    if x < y then -1 else if x > y then 1 else compareBytes xs ys

def qualifierRank (letters : List UInt8) : Nat :=
  if letters == asciiBytes "alpha" then 0
  else if letters == asciiBytes "beta" then 1
  else if letters == asciiBytes "milestone" then 2
  else if letters == asciiBytes "rc" then 3
  else if letters == asciiBytes "snapshot" then 4
  else if letters == [] then 5
  else if letters == asciiBytes "sp" then 6
  else 4

def compareToken (left right : VToken) : Int :=
  match left, right with
  | .number l, .number r =>
    if l.length != r.length then
      if l.length < r.length then -1 else 1
    else
      compareBytes l r
  | .number _, .qualifier _ => 1
  | .qualifier _, .number _ => -1
  | .qualifier l, .qualifier r =>
    let lrank := qualifierRank l
    let rrank := qualifierRank r
    if lrank != rrank then
      if lrank < rrank then -1 else 1
    else
      compareBytes l r

def implicitDefault : VToken → VToken
  | .number _ => .number [48]
  | .qualifier _ => .qualifier []

def nthToken : List VToken → Nat → Option VToken
  | [], _ => none
  | token :: _, 0 => some token
  | _ :: rest, index + 1 => nthToken rest index

def compareAt (left right : List VToken) (index : Nat) : Int :=
  match nthToken left index, nthToken right index with
  | some l, some r => compareToken l r
  | some l, none => compareToken l (implicitDefault l)
  | none, some r => -compareToken r (implicitDefault r)
  | none, none => 0

def compareTokens : List VToken → List VToken → Int
  | [], [] => 0
  | token :: rest, [] =>
    let result := compareToken token (implicitDefault token)
    if result != 0 then result else compareTokens rest []
  | [], token :: rest =>
    let result := -compareToken token (implicitDefault token)
    if result != 0 then result else compareTokens [] rest
  | leftToken :: leftRest, rightToken :: rightRest =>
    let result := compareToken leftToken rightToken
    if result != 0 then result else compareTokens leftRest rightRest

def compareVersions (left right : List UInt8) : Int :=
  compareTokens (tokenize left) (tokenize right)

theorem equivalent_spellings_instance :
    compareVersions ("1rc1".toUTF8.data.toList) ("1cr1".toUTF8.data.toList) = 0 ∧
    compareVersions ("1.0".toUTF8.data.toList) ("1.0.0".toUTF8.data.toList) = 0 ∧
    compareVersions ("1a".toUTF8.data.toList) ("1alpha".toUTF8.data.toList) = 0 := by
  native_decide

theorem numeric_lengths_do_not_require_fixed_width_instance :
    compareVersions ("0000000000000000000000000000000000000002".toUTF8.data.toList)
      ("10".toUTF8.data.toList) = -1 := by
  native_decide

theorem release_rank_order_instance :
    compareVersions ("1rc1".toUTF8.data.toList) ("1ga".toUTF8.data.toList) = -1 ∧
    compareVersions ("1beta".toUTF8.data.toList) ("1rc1".toUTF8.data.toList) = -1 ∧
    compareVersions ("1zz".toUTF8.data.toList) ("1".toUTF8.data.toList) = -1 := by
  native_decide

end ParserProofs.IntroducedAtVersion
