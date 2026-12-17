import Init.Data.List.Find

namespace ParserProofs.CoroutineCapturePrefix

private def lambdaNamePrefix : List UInt64 :=
  "kk_lambda_".toUTF8.data.toList.map UInt8.toUInt64

private def decimalMagnitude (digits : List UInt64) (limit : Nat) : Option Nat :=
  if digits.isEmpty then none else
    digits.foldlM (init := 0) fun value byte =>
      if byte < 48 || byte > 57 then none else
        let next := value * 10 + (byte.toNat - 48)
        if next ≤ limit then some next else none

def lambdaExprID (name : List UInt64) : Option Int := do
  if !lambdaNamePrefix.isPrefixOf name then return ← none
  let suffix := name.drop lambdaNamePrefix.length
  match suffix with
  | 45 :: digits => return -(Int.ofNat (← decimalMagnitude digits 2147483648))
  | 43 :: digits => return Int.ofNat (← decimalMagnitude digits 2147483647)
  | digits => return Int.ofNat (← decimalMagnitude digits 2147483647)

def leadingCount (boundary : Int) (symbols : List UInt64) : Nat :=
  symbols.findIdx fun symbol => boundary ≤ symbol.toInt64.toInt

theorem leadingCount_le_length (boundary : Int) (symbols : List UInt64) :
    leadingCount boundary symbols ≤ symbols.length :=
  List.findIdx_le_length

theorem preceding_symbol_is_capture {boundary : Int} {symbols : List UInt64}
    {index : Nat} (earlier : index < leadingCount boundary symbols)
    (inBounds : index < symbols.length) :
    symbols[index].toInt64.toInt < boundary := by
  have h := List.not_of_lt_findIdx earlier
  simpa using h

theorem first_non_capture_at_boundary {boundary : Int} {symbols : List UInt64}
    (inBounds : leadingCount boundary symbols < symbols.length) :
    boundary ≤ symbols[leadingCount boundary symbols].toInt64.toInt := by
  exact of_decide_eq_true (List.findIdx_getElem (w := inBounds))

end ParserProofs.CoroutineCapturePrefix
