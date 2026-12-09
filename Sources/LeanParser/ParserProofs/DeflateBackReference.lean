import Std

namespace ParserProofs.DeflateBackReference

structure Code where
  base : Nat
  extraBitCount : Nat
  deriving DecidableEq

def lengthCode (symbol : Nat) : Option Code :=
  if symbol < 257 then none
  else if symbol < 265 then some ⟨symbol - 254, 0⟩
  else if symbol < 285 then
    let index := symbol - 257
    let extra := index / 4 - 1
    some ⟨(4 + index % 4) * 2 ^ extra + 3, extra⟩
  else if symbol = 285 then some ⟨258, 0⟩
  else none

def distanceCode (symbol : Nat) : Option Code :=
  if symbol < 4 then some ⟨symbol + 1, 0⟩
  else if symbol < 30 then
    let extra := symbol / 2 - 1
    some ⟨(2 + symbol % 2) * 2 ^ extra + 1, extra⟩
  else none

theorem lengthCode_valid (symbol : Nat) :
    (lengthCode symbol).isSome = true ↔ 257 ≤ symbol ∧ symbol ≤ 285 := by
  unfold lengthCode
  split
  · simp; omega
  · split
    · simp; omega
    · split
      · simp; omega
      · split <;> simp_all <;> omega

theorem distanceCode_valid (symbol : Nat) :
    (distanceCode symbol).isSome = true ↔ symbol < 30 := by
  unfold distanceCode
  split
  · simp; omega
  · split <;> simp_all

theorem lengthCode_table :
    (List.range 29).map (fun index => lengthCode (257 + index)) =
      ([⟨3, 0⟩, ⟨4, 0⟩, ⟨5, 0⟩, ⟨6, 0⟩, ⟨7, 0⟩, ⟨8, 0⟩, ⟨9, 0⟩, ⟨10, 0⟩,
        ⟨11, 1⟩, ⟨13, 1⟩, ⟨15, 1⟩, ⟨17, 1⟩, ⟨19, 2⟩, ⟨23, 2⟩, ⟨27, 2⟩, ⟨31, 2⟩,
        ⟨35, 3⟩, ⟨43, 3⟩, ⟨51, 3⟩, ⟨59, 3⟩, ⟨67, 4⟩, ⟨83, 4⟩, ⟨99, 4⟩, ⟨115, 4⟩,
        ⟨131, 5⟩, ⟨163, 5⟩, ⟨195, 5⟩, ⟨227, 5⟩, ⟨258, 0⟩] : List Code).map some := by
  decide

theorem distanceCode_table :
    (List.range 30).map distanceCode =
      ([⟨1, 0⟩, ⟨2, 0⟩, ⟨3, 0⟩, ⟨4, 0⟩, ⟨5, 1⟩, ⟨7, 1⟩, ⟨9, 2⟩, ⟨13, 2⟩,
        ⟨17, 3⟩, ⟨25, 3⟩, ⟨33, 4⟩, ⟨49, 4⟩, ⟨65, 5⟩, ⟨97, 5⟩, ⟨129, 6⟩, ⟨193, 6⟩,
        ⟨257, 7⟩, ⟨385, 7⟩, ⟨513, 8⟩, ⟨769, 8⟩, ⟨1025, 9⟩, ⟨1537, 9⟩, ⟨2049, 10⟩, ⟨3073, 10⟩,
        ⟨4097, 11⟩, ⟨6145, 11⟩, ⟨8193, 12⟩, ⟨12289, 12⟩, ⟨16385, 13⟩, ⟨24577, 13⟩] : List Code).map some := by
  decide

end ParserProofs.DeflateBackReference
