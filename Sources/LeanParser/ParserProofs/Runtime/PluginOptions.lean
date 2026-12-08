/- Length-prefixed plugin option extraction for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes. -/
import ParserProofs.PluginOptions

namespace ParserProofs.Runtime.PluginOptions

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
  ⟨packOutput (ParserProofs.PluginOptions.plan input.bytes.toList)⟩

end ParserProofs.Runtime.PluginOptions
