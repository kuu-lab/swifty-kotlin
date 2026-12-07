import ParserProofs.LEB128

namespace ParserProofs.WasmStorageSections

open ParserProofs.LEB128

structure Global where
  isMutable : Bool
  initialValue : Int

private def minimumOnly (minimum : Nat) : List Nat :=
  0x00 :: encodeUnsigned minimum

def tablePayload (functionCount : Nat) : List Nat :=
  0x01 :: 0x70 :: minimumOnly (max functionCount 1)

def memoryPayload (minPages : Nat) : List Nat :=
  0x01 :: minimumOnly minPages

def globalEntry (global : Global) : List Nat :=
  [0x7e, if global.isMutable then 0x01 else 0x00, 0x42] ++
    encodeSigned global.initialValue ++ [0x0b]

private def frame (id : Nat) (payload : List Nat) : List Nat :=
  id :: (encodeUnsigned payload.length ++ payload)

def encode (functionCount minPages : Nat) (globals : List Global) : List Nat :=
  frame 4 (tablePayload functionCount) ++ frame 5 (memoryPayload minPages) ++
    match globals with
    | [] => []
    | _ :: _ => frame 6 (encodeUnsigned globals.length ++ globals.flatMap globalEntry)

theorem table_minimum_only (functionCount : Nat) :
    ∃ limit, tablePayload functionCount = [0x01, 0x70, 0x00] ++ limit ∧
      CanonicalUnsigned limit ∧ decodeUnsigned limit = max functionCount 1 :=
  ⟨encodeUnsigned (max functionCount 1), rfl, encodeUnsigned_canonical _,
    decodeUnsigned_encodeUnsigned _⟩

theorem memory_preserves_pages (minPages : Nat) :
    ∃ limit, memoryPayload minPages = [0x01, 0x00] ++ limit ∧
      CanonicalUnsigned limit ∧ decodeUnsigned limit = minPages :=
  ⟨encodeUnsigned minPages, rfl, encodeUnsigned_canonical _, decodeUnsigned_encodeUnsigned _⟩

theorem global_preserves_mutability_and_initializer (global : Global) :
    ∃ immediate,
      globalEntry global = [0x7e, global.isMutable.toNat, 0x42] ++ immediate ++ [0x0b] ∧
      CanonicalSigned immediate ∧ decodeSigned immediate = global.initialValue := by
  refine ⟨encodeSigned global.initialValue, ?_, encodeSigned_canonical _,
    decodeSigned_encodeSigned _⟩
  cases global with
  | mk isMutable initialValue => cases isMutable <;> rfl

end ParserProofs.WasmStorageSections
