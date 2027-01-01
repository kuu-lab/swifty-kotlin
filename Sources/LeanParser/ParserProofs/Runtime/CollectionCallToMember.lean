import ParserProofs.CollectionCallToMember

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.CollectionCallPropagation

open ParserProofs.CollectionCallPropagation

structure Input where
  operation : Operation
  listReceiver : Bool
  mapReceiver : Bool
  rangeReceiver : Bool

structure Output where
  addList : Bool
  addMap : Bool

-- @describe scalar ParserProofs.Runtime.CollectionCallPropagation.run
def run (input : Input) : Output :=
  let result := propagate input.operation input.listReceiver input.mapReceiver input.rangeReceiver
  { addList := result.addList, addMap := result.addMap }

end ParserProofs.Runtime.CollectionCallPropagation
end

section
namespace ParserProofs.Runtime.CollectionHOFRewrite

open ParserProofs.CollectionHOFRewritePlan

-- @describe scalar ParserProofs.Runtime.CollectionHOFRewrite.run
def run (input : Input) : Result :=
  ParserProofs.CollectionHOFRewritePlan.run input

end ParserProofs.Runtime.CollectionHOFRewrite
end

section
namespace ParserProofs.Runtime.CollectionMemberRewrite

-- @describe word ParserProofs.Runtime.CollectionMemberRewrite.run
def run (input : ParserProofs.CollectionMemberRewrite.Input) : ParserProofs.CollectionMemberRewrite.Plan :=
  ParserProofs.CollectionMemberRewrite.run input

end ParserProofs.Runtime.CollectionMemberRewrite
end
