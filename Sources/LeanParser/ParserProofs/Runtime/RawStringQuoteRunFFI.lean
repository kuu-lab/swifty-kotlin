import ParserProofs.RawStringQuoteRun

namespace RawStringQuoteRun.FFI

@[export kswiftk_lean_raw_string_quote_body_length]
def bodyLength (length : UInt64) : UInt64 :=
  UInt64.ofNat (split length.toNat).bodyEnd

theorem bodyLengthExact (length : UInt64) :
    (bodyLength length).toNat = (split length.toNat).bodyEnd := by
  have ⟨hBody, hEnd⟩ := rangesPartitionRun length.toNat
  have hFit : (split length.toNat).bodyEnd < 2 ^ 64 := by
    rw [hEnd] at hBody
    exact Nat.lt_of_le_of_lt hBody length.toBitVec.isLt
  simp [bodyLength, UInt64.toNat_ofNat, Nat.mod_eq_of_lt hFit]

end RawStringQuoteRun.FFI
