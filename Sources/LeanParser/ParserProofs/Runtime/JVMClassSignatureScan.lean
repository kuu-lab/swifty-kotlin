import ParserProofs.JVMClassSignature

namespace ParserProofs.Runtime.JVMClassSignatureScan

open ParserProofs.JVMClassSignature

structure Input where
  bytes : ByteArray

structure Result where
  valid : UInt8
  spans : Array UInt64

private def encode (words : Array UInt64) : Part → Array UInt64
  | .parameter start stop => words.push 0 |>.push (UInt64.ofNat start)
      |>.push (UInt64.ofNat stop) |>.push 0
  | .bound start stop => words.push 1 |>.push (UInt64.ofNat start)
      |>.push (UInt64.ofNat stop) |>.push 0
  | .supertype start stop firstArguments => words.push 2 |>.push (UInt64.ofNat start)
      |>.push (UInt64.ofNat stop) |>.push (UInt64.ofNat (firstArguments.getD 0))

-- @describe word
def run (input : Input) : Result :=
  match scan input.bytes with
  | none => ⟨0, #[]⟩
  | some result => ⟨1, result.parts.foldl encode #[]⟩

end ParserProofs.Runtime.JVMClassSignatureScan
