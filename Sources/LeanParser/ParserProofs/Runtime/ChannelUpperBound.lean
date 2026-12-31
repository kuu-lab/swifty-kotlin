import ParserProofs.TypeGraph

namespace ParserProofs.Runtime.ChannelUpperBound

open ParserProofs.TypeGraph

@[extern "kswiftk_lean_channel_bound_word"]
opaque readWord (context : USize) (operation : UInt8) (id : UInt32) : IO UInt32

@[extern "kswiftk_lean_channel_bound_words"]
opaque readWords (context : USize) (operation : UInt8) (id : UInt32) : IO (Array UInt32)

private def inspect (context : USize) (candidate : UInt32) : IO Node := do
  match (← readWords context 1 candidate).toList with
  | [1, readable, symbol] => return .nominal readable symbol
  | 2 :: parts => return .intersection parts
  | [3, symbol] => return .parameter symbol none
  | [3, symbol, upper] => return .parameter symbol (some upper)
  | _ => return .terminal

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.ChannelUpperBound.find ParserProofs.Runtime.ChannelUpperBound.readWord ParserProofs.Runtime.ChannelUpperBound.readWords
@[export kswiftk_lean_find_channel_upper_bound]
def find (context : USize) (root : UInt32) : IO UInt64 := do
  let queries : Queries IO := {
    readableCapture := readWord context 0
    inspect := inspect context
    declaredBounds := fun symbol => do return (← readWords context 2 symbol).toList
    matchesNominal := fun symbol => do return (← readWord context 3 symbol) != 0
  }
  match ← firstMatchingNominal queries [root] {} with
  | some bound => return bound.toUInt64
  | none => return 0x100000000

end ParserProofs.Runtime.ChannelUpperBound
