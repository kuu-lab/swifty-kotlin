import ParserProofs.ProtoFixed64

namespace ParserProofs.Runtime.ProtoFixed64

structure ScanInput where
  bytes : ByteArray
  offset : UInt64

structure ScanResult where
  outcome : UInt8
  consumed : UInt64
  value : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let offset := input.offset.toNat
  match ProtoFixed64.decode input.bytes.size
      (fun index => (input.bytes.get! index).toNat) offset with
  | .ok (value, next) => ⟨0, UInt64.ofNat (next - offset), UInt64.ofNat value⟩
  | .error .truncated => ⟨1, 0, 0⟩
  | .error .offsetOutOfRange => ⟨2, 0, 0⟩

theorem run_success (input : ScanInput) (value next : Nat)
    (decoded : ProtoFixed64.decode input.bytes.size
      (fun index => (input.bytes.get! index).toNat) input.offset.toNat = .ok (value, next)) :
    (run input).outcome = 0 ∧ (run input).consumed = 8 ∧ (run input).value.toNat = value := by
  obtain ⟨valueEq, nextEq, _⟩ := ProtoFixed64.decode_success _ _ _ _ _ decoded
  have fits : value < 2 ^ 64 := by
    rw [valueEq]
    exact ProtoFixed64.littleEndian_fits_uint64 _ _ (fun index => UInt8.toNat_lt _)
  have consumed : next - input.offset.toNat = 8 := by omega
  simp [run, decoded, consumed, UInt64.toNat_ofNat, Nat.mod_eq_of_lt fits]

theorem run_failure_does_not_consume (input : ScanInput) (error : ProtoFixed64.ReadError)
    (decoded : ProtoFixed64.decode input.bytes.size
      (fun index => (input.bytes.get! index).toNat) input.offset.toNat = .error error) :
    (run input).consumed = 0 := by
  cases error <;> simp [run, decoded]

end ParserProofs.Runtime.ProtoFixed64
