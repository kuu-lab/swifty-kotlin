import Init

set_option warningAsError true

namespace ParserProofs.IntegerLiteral

inductive Kind where
  | int | long | uint | ulong
  deriving DecidableEq

inductive Result where
  | int (value : Int)
  | long (value : Int)
  | uint (value : Nat)
  | ulong (value : Nat)
  | invalidMagnitude
  | signedOverflow
  deriving DecidableEq, Repr

inductive UnsignedKind where
  | ubyte | ushort | uint | ulong

def UnsignedKind.exclusiveLimit : UnsignedKind → Nat
  | .ubyte => 2^8
  | .ushort => 2^16
  | .uint => 2^32
  | .ulong => 2^64

inductive CoercionLiteral where
  | int | uint | ulong
  deriving DecidableEq

def UnsignedKind.coercionLiteral : UnsignedKind → CoercionLiteral
  | .ubyte | .ushort => .int
  | .uint => .uint
  | .ulong => .ulong

def coerceSigned (target : UnsignedKind) (value : Int) : Option CoercionLiteral :=
  if 0 ≤ value ∧ value < Int.ofNat target.exclusiveLimit then
    some target.coercionLiteral
  else none

theorem coerceSigned_eq_some_iff (target : UnsignedKind) (value : Int) (literal : CoercionLiteral) :
    coerceSigned target value = some literal ↔
      0 ≤ value ∧ value < Int.ofNat target.exclusiveLimit ∧ target.coercionLiteral = literal := by
  by_cases fits : 0 ≤ value ∧ value < Int.ofNat target.exclusiveLimit
  · simp [coerceSigned, fits, fits.1, fits.2]
  · simp [coerceSigned, fits, ← and_assoc]

private def uint64Max : Nat := UnsignedKind.ulong.exclusiveLimit - 1

private def splitRadix : List UInt8 → Nat × List UInt8
  | 48 :: marker :: rest =>
    if marker == 120 || marker == 88 then (16, rest)
    else if marker == 98 || marker == 66 then (2, rest)
    else (10, 48 :: marker :: rest)
  | digits => (10, digits)

private def digitValue (radix : Nat) (byte : UInt8) : Option Nat :=
  let code := byte.toNat
  if 48 ≤ code ∧ code ≤ 57 ∧ code - 48 < radix then some (code - 48)
  else if radix = 16 ∧ 65 ≤ code ∧ code ≤ 70 then some (code - 55)
  else if radix = 16 ∧ 97 ≤ code ∧ code ≤ 102 then some (code - 87)
  else none

private def step (radix acc digit : Nat) : Nat := acc * radix + digit

-- Bound the intermediate accumulator even for arbitrarily long malformed tokens.
private def accumulate (radix acc : Nat) (digits : List Nat) : Option Nat :=
  if acc ≤ uint64Max then
    match digits with
    | [] => some acc
    | digit :: rest => accumulate radix (step radix acc digit) rest
  else none

def magnitude? (radix : Nat) : List Nat → Option Nat
  | [] => none
  | digit :: rest => accumulate radix digit rest

def signedValue (negative : Bool) (magnitude : Nat) : Int :=
  if negative then -(Int.ofNat magnitude) else Int.ofNat magnitude

def classifySigned (forceLong : Bool) (value : Int) : Result :=
  if value < -(2^63) ∨ 2^63 ≤ value then .signedOverflow
  else if forceLong || decide (value < -(2^31) ∨ 2^31 ≤ value) then .long value
  else .int value

def classifyUnsigned (forceLong : Bool) (magnitude : Nat) : Result :=
  if forceLong || decide (UnsignedKind.uint.exclusiveLimit ≤ magnitude) then .ulong magnitude else .uint magnitude

private def normalize (bytes : List UInt8) : List UInt8 := bytes.filter (· != 95)

def decode (kind : Kind) (bytes : List UInt8) : Result :=
  let signed := kind == .int || kind == .long
  let bytes := normalize bytes
  let negative := signed && bytes.head? == some 45
  let (radix, body) := splitRadix (if negative then bytes.drop 1 else bytes)
  -- The lexer owns suffix recognition and diagnostics. The old value decoder
  -- filtered non-digits, including suffixes and malformed exponent punctuation.
  match magnitude? radix (body.filterMap (digitValue radix)) with
  | none => .invalidMagnitude
  | some magnitude =>
    if signed then classifySigned (kind == .long) (signedValue negative magnitude)
    else classifyUnsigned (kind == .ulong) magnitude

-- Prefix minus folds just Int.MIN_VALUE. This follows the old strict magnitude
-- check, which did not filter non-digits after normalizing underscores.
def isIntMinMagnitude (bytes : List UInt8) : Bool :=
  let (radix, body) := splitRadix (normalize bytes)
  let body := if body.head? == some 43 then body.drop 1 else body
  let digits := body.filterMap (digitValue radix)
  digits.length == body.length && magnitude? radix digits == some (2^31)

private theorem foldl_ge (radix acc : Nat) (digits : List Nat) (h : 0 < radix) :
    acc ≤ digits.foldl (step radix) acc := by
  induction digits generalizing acc with
  | nil => exact Nat.le_refl _
  | cons digit rest ih =>
    exact Nat.le_trans (Nat.le_trans (Nat.le_mul_of_pos_right acc h) (Nat.le_add_right _ _))
      (ih (step radix acc digit))

private theorem accumulate_eq_some_iff (radix acc value : Nat) (digits : List Nat)
    (h : 0 < radix) :
    accumulate radix acc digits = some value ↔
      value = digits.foldl (step radix) acc ∧ value ≤ uint64Max := by
  induction digits generalizing acc with
  | nil =>
    simp [accumulate, eq_comm]
    omega
  | cons digit rest ih =>
    by_cases bound : acc ≤ uint64Max
    · simp [accumulate, bound, ih]
    · have exceeds := foldl_ge radix acc (digit :: rest) h
      constructor
      · simp [accumulate, bound]
      · rintro ⟨rfl, within⟩
        exact False.elim (bound (Nat.le_trans exceeds within))

theorem decode_empty (kind : Kind) : decode kind [] = .invalidMagnitude := by
  cases kind <;> rfl

theorem magnitude_empty (radix : Nat) : magnitude? radix [] = none := rfl

theorem magnitude_eq_some_iff (radix digit value : Nat) (rest : List Nat) (h : 0 < radix) :
    magnitude? radix (digit :: rest) = some value ↔
      value = rest.foldl (fun acc digit => acc * radix + digit) digit ∧ value ≤ 2^64 - 1 :=
  accumulate_eq_some_iff radix digit value rest h

theorem magnitude_overflow (radix digit : Nat) (rest : List Nat) (h : 0 < radix)
    (overflow : 2^64 ≤ rest.foldl (fun acc digit => acc * radix + digit) digit) :
    magnitude? radix (digit :: rest) = none := by
  cases result : magnitude? radix (digit :: rest) with
  | none => rfl
  | some value =>
    have ⟨eq, within⟩ := (magnitude_eq_some_iff radix digit value rest h).mp result
    omega

theorem signed_int_iff (forceLong : Bool) (value : Int) :
    classifySigned forceLong value = .int value ↔
      forceLong = false ∧ -(2^31) ≤ value ∧ value < 2^31 := by
  cases forceLong <;> simp [classifySigned] <;> split <;> simp_all <;> omega

theorem signed_long_iff (forceLong : Bool) (value : Int) :
    classifySigned forceLong value = .long value ↔
      -(2^63) ≤ value ∧ value < 2^63 ∧
        (forceLong = true ∨ value < -(2^31) ∨ 2^31 ≤ value) := by
  cases forceLong <;> simp [classifySigned] <;> split <;> simp_all <;> omega

theorem signed_overflow_iff (forceLong negative : Bool) (magnitude : Nat) :
    classifySigned forceLong (signedValue negative magnitude) = .signedOverflow ↔
      (if negative then 2^63 < magnitude else 2^63 ≤ magnitude) := by
  cases forceLong <;> cases negative <;> simp [classifySigned, signedValue] <;>
    (try split) <;> (try simp_all) <;> omega

theorem unsigned_int_iff (forceLong : Bool) (value : Nat) :
    classifyUnsigned forceLong value = .uint value ↔ forceLong = false ∧ value < 2^32 := by
  cases forceLong <;> simp [classifyUnsigned, UnsignedKind.exclusiveLimit] <;> split <;> simp_all <;> omega

theorem unsigned_long_iff (forceLong : Bool) (value : Nat) :
    classifyUnsigned forceLong value = .ulong value ↔ forceLong = true ∨ 2^32 ≤ value := by
  cases forceLong <;> simp [classifyUnsigned, UnsignedKind.exclusiveLimit] <;> split <;> simp_all

end ParserProofs.IntegerLiteral
