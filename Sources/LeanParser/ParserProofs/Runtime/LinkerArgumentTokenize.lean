/-
Byte-array linker argument tokenizer for the generated word binding.
-/
import ParserProofs.LinkerArgumentTokenize

namespace ParserProofs.Runtime.LinkerArgumentTokenize

open ParserProofs.LinkerArgumentTokenize

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def packOutput (bytes : List UInt8) : Array UInt64 := Id.run do
  let arr := bytes.toArray
  let total := arr.size
  let wordCount := (total + 7) / 8
  let mut words : Array UInt64 := Array.mkEmpty (wordCount + 1)
  words := words.push (UInt64.ofNat total)
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if idx < total then
        word := word ||| (arr[idx]!.toUInt64 <<< (UInt64.ofNat (b * 8)))
    words := words.push word
  return words

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨packOutput (ltEncodeResult (ltTokenize input.bytes.toList))⟩

end ParserProofs.Runtime.LinkerArgumentTokenize
