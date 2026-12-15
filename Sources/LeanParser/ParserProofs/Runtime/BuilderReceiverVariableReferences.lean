import ParserProofs.BuilderReceiverConstraints

namespace ParserProofs.Runtime.BuilderReceiverVariableReferences

structure ScanInput where
  symbols : Array UInt64
  sessionSymbolCount : UInt64

structure ScanResult where
  referenced : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let split := input.sessionSymbolCount.toNat
  ⟨BuilderReceiverConstraints.referencesSession
    (input.symbols.extract 0 split) (input.symbols.extract split input.symbols.size)⟩

end ParserProofs.Runtime.BuilderReceiverVariableReferences
