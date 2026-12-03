import ParserProofs.TestInheritance

/-!
FFI wrapper for the test inheritance application step.

Input words: `[n, id0, nameId0, priv0, tags0, ..., declNameId, declOverride,
declParamsEmpty, declReceiverNil, declContextEmpty, declTags, testBit,
ignoreBit, lifecycleMask]` — 4 words per inherited method then 9 trailing.
Output words: `[kept, removeCount, removedId0, ..., annotations]`.
-/
namespace ParserProofs.Runtime.TestInheritanceFFI

open ParserProofs

@[extern "kswiftk_lean_test_inheritance_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_test_inheritance_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_test_inheritance_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 10 then
    return failure
  let n := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (10 + 4 * n) then
    return failure
  let mut methods : List TIMethod := []
  for i in [0:n] do
    let base := 1 + 4 * i
    methods := ⟨
      (readWord context (UInt64.ofNat base)).toNat,
      (readWord context (UInt64.ofNat (base + 1))).toNat,
      (readWord context (UInt64.ofNat (base + 2))).toNat != 0,
      (readWord context (UInt64.ofNat (base + 3))).toNat⟩ :: methods
  let tail := 1 + 4 * n
  let decl : TIDecl := ⟨
    (readWord context (UInt64.ofNat tail)).toNat,
    (readWord context (UInt64.ofNat (tail + 1))).toNat != 0,
    (readWord context (UInt64.ofNat (tail + 2))).toNat != 0,
    (readWord context (UInt64.ofNat (tail + 3))).toNat != 0,
    (readWord context (UInt64.ofNat (tail + 4))).toNat != 0,
    (readWord context (UInt64.ofNat (tail + 5))).toNat⟩
  let testBit := (readWord context (UInt64.ofNat (tail + 6))).toNat
  let ignoreBit := (readWord context (UInt64.ofNat (tail + 7))).toNat
  let lifecycleMask := (readWord context (UInt64.ofNat (tail + 8))).toNat
  let outcome := tiApply methods.reverse decl testBit ignoreBit lifecycleMask
  writeWord context (if outcome.kept then 1 else 0)
  writeWord context (UInt64.ofNat outcome.removeIds.length)
  for id in outcome.removeIds do
    writeWord context (UInt64.ofNat id)
  writeWord context (UInt64.ofNat outcome.annotations)
  return UInt64.ofNat (3 + outcome.removeIds.length)

end ParserProofs.Runtime.TestInheritanceFFI
