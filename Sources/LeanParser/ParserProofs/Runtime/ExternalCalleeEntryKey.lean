/-
Record-shaped callee entry key composition for the generated word binding.
-/
import ParserProofs.ExternalCalleeNames

namespace ParserProofs.Runtime.ExternalCalleeEntryKey

structure Input where
  rawKey : UInt64
  canonicalStringLengthKey : UInt64
  kind : UInt64
  argumentCount : UInt64

structure Result where
  key : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (ParserProofs.ExternalCalleeNames.effectiveEntryKey input.rawKey.toNat
    input.canonicalStringLengthKey.toNat (ParserProofs.ExternalCalleeNames.decodeCalleeKind input.kind)
    input.argumentCount.toNat)⟩


end ParserProofs.Runtime.ExternalCalleeEntryKey
