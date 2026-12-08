/-
Record-shaped test-inheritance application for the generated scan binding.
Methods are flat 4-word records; the declaration and bit masks ride as fixed
parameters. Output: kept/annotations fixed, removal IDs in the trailing array.
-/
import ParserProofs.TestInheritance

namespace ParserProofs.Runtime.TestInheritance

open ParserProofs

structure Input where
  methods : Array UInt64
  declNameId : UInt64
  declOverride : UInt64
  declParamsEmpty : UInt64
  declReceiverNil : UInt64
  declContextEmpty : UInt64
  declTags : UInt64
  testBit : UInt64
  ignoreBit : UInt64
  lifecycleMask : UInt64

structure Result where
  kept : UInt64
  annotations : UInt64
  removeIds : Array UInt64

private def decodeMethods (words : Array UInt64) : List TIMethod :=
  let count := words.size / 4
  (List.range count).map fun i =>
    let base := i * 4
    ⟨words[base]!.toNat, words[base + 1]!.toNat, words[base + 2]! != 0, words[base + 3]!.toNat⟩

-- @describe word
def run (input : Input) : Result :=
  let decl : TIDecl := ⟨
    input.declNameId.toNat, input.declOverride != 0, input.declParamsEmpty != 0,
    input.declReceiverNil != 0, input.declContextEmpty != 0, input.declTags.toNat⟩
  let outcome := tiApply (decodeMethods input.methods) decl
    input.testBit.toNat input.ignoreBit.toNat input.lifecycleMask.toNat
  ⟨if outcome.kept then 1 else 0, UInt64.ofNat outcome.annotations,
    (outcome.removeIds.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.TestInheritance
