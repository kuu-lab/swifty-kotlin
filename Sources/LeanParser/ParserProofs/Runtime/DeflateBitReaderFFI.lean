import ParserProofs.DeflateBitReader

namespace ParserProofs.Runtime.DeflateBitReaderFFI

open ParserProofs.DeflateBitReader

@[extern "kswiftk_lean_deflate_bit_reader_byte_at"]
opaque byteAt (input index : USize) : UInt8

@[extern "kswiftk_lean_deflate_bit_reader_finish"]
opaque finish (output index bitCount : USize) (buffer value : UInt64) : IO UInt64

@[export kswiftk_lean_deflate_bit_reader_scan]
def scan (input inputCount output index bitCount : USize) (buffer : UInt64)
    (operation : UInt8) (argument : USize) : IO UInt64 := do
  let state : State := ⟨buffer, bitCount.toNat, index.toNat⟩
  let count := argument.toNat
  let (next, value) :=
    if operation == 2 then
      (consume state count, 0)
    else if operation == 3 then
      (seek count, 0)
    else
      -- Peek and read request at most 32 bits, so four byte loads suffice.
      let filled := refill (fun i => byteAt input i.toUSize) inputCount.toNat count state 4
      match peek filled count with
      | none => (filled, 18446744073709551615)
      | some value => (if operation == 1 then consume filled count else filled, value)
  finish output next.index.toUSize next.bitCount.toUSize next.buffer value

end ParserProofs.Runtime.DeflateBitReaderFFI
