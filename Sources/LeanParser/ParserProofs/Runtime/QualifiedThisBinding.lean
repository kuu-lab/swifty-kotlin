namespace ParserProofs.Runtime.QualifiedThisBinding

structure Input where
  receiverParameter : UInt64
  extensionReceiver : UInt64
  objectSingleton : UInt64
  localReceiver : UInt64

structure Result where
  symbol : UInt32
  hasSymbol : UInt8
  useLocalType : UInt8

def selectSymbol (parameter extensionReceiver singleton : Option UInt32) : Option UInt32 :=
  parameter <|> extensionReceiver <|> singleton

def usesLocalType (selected localReceiver : Option UInt32) : Bool :=
  selected.isSome && selected == localReceiver

theorem parameter_takes_precedence (symbol : UInt32) (extensionReceiver singleton : Option UInt32) :
    selectSymbol (some symbol) extensionReceiver singleton = some symbol := rfl

theorem extension_takes_precedence (symbol : UInt32) (singleton : Option UInt32) :
    selectSymbol none (some symbol) singleton = some symbol := rfl

theorem falls_back_to_singleton (singleton : Option UInt32) :
    selectSymbol none none singleton = singleton := rfl

theorem usesLocalType_iff (selected localReceiver : Option UInt32) :
    usesLocalType selected localReceiver = true ↔
      ∃ symbol, selected = some symbol ∧ localReceiver = some symbol := by
  cases selected <;> cases localReceiver <;> simp [usesLocalType]
  exact eq_comm

private def decodeSymbol (word : UInt64) : Option UInt32 :=
  if word <= 0xFFFFFFFF then some word.toUInt32 else none

-- @describe scalar
def run (input : Input) : Result :=
  let symbol := selectSymbol (decodeSymbol input.receiverParameter) (decodeSymbol input.extensionReceiver)
    (decodeSymbol input.objectSingleton)
  ⟨symbol.getD 0, if symbol.isSome then 1 else 0,
    if usesLocalType symbol (decodeSymbol input.localReceiver) then 1 else 0⟩

end ParserProofs.Runtime.QualifiedThisBinding
