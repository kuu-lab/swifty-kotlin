import ParserProofs.CollectionCallPropagation

namespace ParserProofs.Runtime.CollectionCallPropagation

open ParserProofs.CollectionCallPropagation

structure Input where
  operation : UInt8
  listReceiver : UInt8
  mapReceiver : UInt8
  rangeReceiver : UInt8

structure Output where
  addList : UInt8
  addMap : UInt8

-- @describe scalar
def run (input : Input) : Output :=
  let result := propagate (Operation.ofCode input.operation)
    (input.listReceiver != 0) (input.mapReceiver != 0) (input.rangeReceiver != 0)
  { addList := if result.addList then 1 else 0
    addMap := if result.addMap then 1 else 0 }

end ParserProofs.Runtime.CollectionCallPropagation
