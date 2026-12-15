import ParserProofs.CollectionCallPropagation

namespace ParserProofs.Runtime.CollectionCallPropagation

open ParserProofs.CollectionCallPropagation

structure Input where
  operation : UInt8
  listReceiver : Bool
  mapReceiver : Bool
  rangeReceiver : Bool

structure Output where
  addList : Bool
  addMap : Bool

-- @describe scalar
def run (input : Input) : Output :=
  let result := propagate (Operation.ofCode input.operation)
    input.listReceiver input.mapReceiver input.rangeReceiver
  { addList := result.addList
    addMap := result.addMap }

end ParserProofs.Runtime.CollectionCallPropagation
