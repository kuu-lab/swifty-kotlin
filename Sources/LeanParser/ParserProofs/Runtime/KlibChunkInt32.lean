namespace ParserProofs.Runtime.KlibChunkInt32

structure Input where
  byteCount : UInt64
  offsetBits : UInt64
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8

structure Result where
  valid : Bool
  bits : UInt32

-- @describe word
def run (input : Input) : Result :=
  let offset := input.offsetBits.toInt64.toInt
  if 0 ≤ offset ∧ offset + 4 ≤ (input.byteCount.toNat : Int) then
    ⟨true, (input.first.toUInt32 <<< 24) ||| (input.second.toUInt32 <<< 16) |||
      (input.third.toUInt32 <<< 8) ||| input.fourth.toUInt32⟩
  else
    ⟨false, 0⟩

end ParserProofs.Runtime.KlibChunkInt32
