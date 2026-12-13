import ParserProofs.ToCollectionRewrite

namespace ParserProofs.Runtime.ToCollectionRewritePlan

open ParserProofs.ToCollectionRewrite

structure Input where
  receiverList : UInt8
  receiverSet : UInt8
  receiverArray : UInt8
  receiverSequence : UInt8
  destinationList : UInt8
  destinationSet : UInt8

structure Result where
  plan : UInt8

-- @describe scalar
def runtimeCode : Runtime → UInt8
  | .none => 0
  | .collection => 1
  | .sequence => 2

def resultKindCode : ResultKind → UInt8
  | .untracked => 0
  | .list => 8
  | .set => 16

def run (input : Input) : Result :=
  let result := ParserProofs.ToCollectionRewrite.plan
    { isList := input.receiverList == 1
      isSet := input.receiverSet == 1
      isArray := input.receiverArray == 1
      isSequence := input.receiverSequence == 1 }
    { isList := input.destinationList == 1
      isSet := input.destinationSet == 1 }
  { plan := runtimeCode result.runtime |||
      (if result.aliasesDestination then 4 else 0) |||
      resultKindCode result.resultKind }

end ParserProofs.Runtime.ToCollectionRewritePlan
