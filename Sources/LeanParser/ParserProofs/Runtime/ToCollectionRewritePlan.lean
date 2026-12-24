import ParserProofs.CollectionCallToMember

namespace ParserProofs.Runtime.ToCollectionRewritePlan

open ParserProofs.ToCollectionRewrite

structure Input where
  receiverList : Bool
  receiverSet : Bool
  receiverArray : Bool
  receiverSequence : Bool
  destinationList : Bool
  destinationSet : Bool

structure Result where
  runtime : Runtime
  aliasesDestination : Bool
  resultKind : ResultKind

-- @describe scalar
def run (input : Input) : Result :=
  let result := ParserProofs.ToCollectionRewrite.plan
    { isList := input.receiverList
      isSet := input.receiverSet
      isArray := input.receiverArray
      isSequence := input.receiverSequence }
    { isList := input.destinationList
      isSet := input.destinationSet }
  { runtime := result.runtime
    aliasesDestination := result.aliasesDestination
    resultKind := result.resultKind }

end ParserProofs.Runtime.ToCollectionRewritePlan
