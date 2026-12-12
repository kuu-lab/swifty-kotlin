import Init.Data.Array.Bootstrap
import Init.Data.UInt.Bitwise

namespace ParserProofs.StdlibSnapshotFingerprint

def seed : UInt64 := 0x9e3779b97f4a7c15

def step (state : UInt64) (byte : UInt8) : UInt64 :=
  state ^^^ (byte.toUInt64 + seed + (state <<< 6) + (state >>> 2))

def secondLane (bytes : ByteArray) : UInt64 :=
  bytes.data.foldl step seed

def legacyStep (state : Nat) (byte : UInt8) : Nat :=
  state ^^^ ((byte.toNat + 0x9e3779b97f4a7c15 + (state <<< 6) + (state >>> 2)) % 2^64)

theorem step_matchesLegacy (state : UInt64) (byte : UInt8) :
    (step state byte).toNat = legacyStep state.toNat byte := by
  unfold step legacyStep
  rw [UInt64.toNat_xor]
  congr 1
  rw [UInt64.toNat_add, UInt64.toNat_add, UInt64.toNat_add, UInt8.toNat_toUInt64,
    UInt64.toNat_shiftLeft, UInt64.toNat_shiftRight,
    show seed.toNat = 0x9e3779b97f4a7c15 from rfl,
    show (6 : UInt64).toNat % 64 = 6 from rfl,
    show (2 : UInt64).toNat % 64 = 2 from rfl]
  simp only [Nat.mod_add_mod, Nat.add_mod_mod, Nat.add_assoc]

private theorem fold_matchesLegacy {First : Type} (firstStep : First → UInt8 → First)
    (bytes : List UInt8) (first : First) (second : UInt64) :
    (bytes.foldl step second).toNat =
      (bytes.foldl (fun lanes byte => (firstStep lanes.1 byte, legacyStep lanes.2 byte))
        (first, second.toNat)).2 := by
  induction bytes generalizing first second with
  | nil => rfl
  | cons byte rest ih =>
    simp only [List.foldl_cons, ← step_matchesLegacy]
    exact ih (firstStep first byte) (step second byte)

theorem secondLane_matchesLegacy {First : Type} (firstStep : First → UInt8 → First)
    (bytes : ByteArray) (first : First) :
    (secondLane bytes).toNat =
      (bytes.data.toList.foldl (fun lanes byte => (firstStep lanes.1 byte, legacyStep lanes.2 byte))
        (first, 0x9e3779b97f4a7c15)).2 := by
  rw [secondLane, ← Array.foldl_toList]
  exact fold_matchesLegacy firstStep bytes.data.toList first seed

end ParserProofs.StdlibSnapshotFingerprint
