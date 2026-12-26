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

-- @describe scalar
def run (input : Input) : ParserProofs.ToCollectionRewrite.Plan :=
  ParserProofs.ToCollectionRewrite.plan
    { isList := input.receiverList
      isSet := input.receiverSet
      isArray := input.receiverArray
      isSequence := input.receiverSequence }
    { isList := input.destinationList
      isSet := input.destinationSet }

end ParserProofs.Runtime.ToCollectionRewritePlan
