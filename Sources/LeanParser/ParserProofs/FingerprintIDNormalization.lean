set_option warningAsError true

namespace ParserProofs.FingerprintIDNormalization

structure NormalizedExpr where
  isInvalid : Bool
  number : Nat
  isFirst : Bool
  deriving Repr, DecidableEq

structure NormalizedLabel where
  number : Nat
  isFirst : Bool
  deriving Repr, DecidableEq

structure Normalization where
  exprs : List NormalizedExpr
  labels : List NormalizedLabel
  deriving Repr, DecidableEq

def parseWords : List UInt8 → Nat → List Nat
  | _, 0 => []
  | b0 :: b1 :: b2 :: b3 :: rest, count + 1 =>
    (b0.toNat + b1.toNat * 256 + b2.toNat * 65536 + b3.toNat * 16777216) :: parseWords rest count
  | _, _ + 1 => []

def dropBytes (bytes : List UInt8) : Nat → List UInt8
  | 0 => bytes
  | count + 1 => dropBytes bytes.tail count

def normalizeExprEvents : List Nat → List Nat → List NormalizedExpr
  | [], _ => []
  | raw :: rest, seen =>
    if raw == 4294967295 then
      ⟨true, 0, false⟩ :: normalizeExprEvents rest seen
    else if seen.any (· == raw) then
      ⟨false, seen.idxOf raw, false⟩ :: normalizeExprEvents rest seen
    else
      ⟨false, seen.length, true⟩ :: normalizeExprEvents rest (seen ++ [raw])

def normalizeLabelEvents : List Nat → List Nat → List NormalizedLabel
  | [], _ => []
  | raw :: rest, seen =>
    if seen.any (· == raw) then
      ⟨seen.idxOf raw, false⟩ :: normalizeLabelEvents rest seen
    else
      ⟨seen.length, true⟩ :: normalizeLabelEvents rest (seen ++ [raw])

def normalize (exprs labels : List Nat) : Normalization :=
  ⟨normalizeExprEvents exprs [], normalizeLabelEvents labels []⟩

theorem same_id_gets_same_expr_number_instance :
    normalize [7, 9, 7] [] = ⟨[⟨false,0,true⟩, ⟨false,1,true⟩, ⟨false,0,false⟩], []⟩ := by
  native_decide

theorem expr_and_label_series_are_independent_instance :
    normalize [5] [5] = ⟨[⟨false,0,true⟩], [⟨0,true⟩]⟩ := by
  native_decide

theorem invalid_expr_is_not_numbered_instance :
    normalize [4294967295, 3, 4294967295, 3] [] =
      ⟨[⟨true,0,false⟩, ⟨false,0,true⟩, ⟨true,0,false⟩, ⟨false,0,false⟩], []⟩ := by
  native_decide

theorem repeated_label_uses_first_number_instance :
    normalize [] [2, 4, 2] = ⟨[], [⟨0,true⟩, ⟨1,true⟩, ⟨0,false⟩]⟩ := by
  native_decide

end ParserProofs.FingerprintIDNormalization
