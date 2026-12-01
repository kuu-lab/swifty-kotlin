import ParserProofs.WasmStaticDataLayout

namespace ParserProofs.Runtime.WasmStaticDataLayoutFFI

open ParserProofs.WasmStaticDataLayout

-- Lower word: offset or heap base. Upper word: next cursor or initial pages.
def pack (lower upper : Nat) : UInt64 :=
  UInt64.ofNat (upper * 2^32 + lower)

def rejected : UInt64 := 0xFFFFFFFFFFFFFFFF

theorem pack_spec {lower upper : Nat} (lowFits : lower < 2^32) (highFits : upper < 2^32 - 1) :
    (pack lower upper).toNat % 2^32 = lower ∧
      (pack lower upper).toNat / 2^32 = upper ∧ pack lower upper ≠ rejected := by
  have hPacked : (pack lower upper).toNat = upper * 2^32 + lower :=
    UInt64.toNat_ofNat_of_lt' (by change upper * 2^32 + lower < 2^64; omega)
  refine ⟨?_, ?_, ?_⟩
  · rw [hPacked]
    omega
  · rw [hPacked]
    omega
  · intro h
    have equal := congrArg UInt64.toNat h
    rw [hPacked] at equal
    change _ = 2^64 - 1 at equal
    omega

@[export kswiftk_lean_wasm_static_data_place]
def placeFrom (cursor length : UInt64) : UInt64 :=
  match place cursor.toNat length.toNat with
  | some plan => pack plan.offset plan.nextCursor
  | none => rejected

theorem placeFrom_spec (cursor length : UInt64) :
    match place cursor.toNat length.toNat with
    | some plan =>
      (placeFrom cursor length).toNat % 2^32 = plan.offset ∧
        (placeFrom cursor length).toNat / 2^32 = plan.nextCursor ∧
        placeFrom cursor length ≠ rejected
    | none => placeFrom cursor length = rejected := by
  cases h : place cursor.toNat length.toNat with
  | some plan =>
    obtain ⟨offsetFits, nextCursorFits⟩ := placement_fits_words h
    have offsetWordFits : plan.offset < 2^32 := by omega
    rw [placeFrom, h]
    exact pack_spec offsetWordFits nextCursorFits
  | none => simp [placeFrom, h]

@[export kswiftk_lean_wasm_static_data_finish]
def finishFrom (cursor : UInt64) : UInt64 :=
  match finish cursor.toNat with
  | some plan => pack plan.base plan.pages
  | none => rejected

theorem finishFrom_spec (cursor : UInt64) :
    match finish cursor.toNat with
    | some plan =>
      (finishFrom cursor).toNat % 2^32 = plan.base ∧
        (finishFrom cursor).toNat / 2^32 = plan.pages ∧
        finishFrom cursor ≠ rejected
    | none => finishFrom cursor = rejected := by
  cases h : finish cursor.toNat with
  | some plan =>
    obtain ⟨baseFits, pagesFit⟩ := heap_layout_fits_words h
    rw [finishFrom, h]
    exact pack_spec baseFits pagesFit
  | none => simp [finishFrom, h]

end ParserProofs.Runtime.WasmStaticDataLayoutFFI
