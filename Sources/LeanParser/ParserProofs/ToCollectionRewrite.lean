namespace ParserProofs.ToCollectionRewrite

inductive Runtime where
  | none
  | collection
  | sequence
  deriving DecidableEq, Repr

inductive ResultKind where
  | untracked
  | list
  | set
  deriving DecidableEq, Repr

structure ReceiverFacts where
  isList : Bool
  isSet : Bool
  isArray : Bool
  isSequence : Bool
  deriving DecidableEq, Repr

structure DestinationFacts where
  isList : Bool
  isSet : Bool
  deriving DecidableEq, Repr

structure Plan where
  runtime : Runtime
  aliasesDestination : Bool
  resultKind : ResultKind
  deriving DecidableEq, Repr

def plan (receiver : ReceiverFacts) (destination : DestinationFacts) : Plan :=
  let runtime :=
    if receiver.isList || receiver.isSet || receiver.isArray then
      Runtime.collection
    else if receiver.isSequence then
      Runtime.sequence
    else
      Runtime.none
  let aliasesDestination := match runtime with
    | .none => false
    | _ => true
  let resultKind :=
    if !aliasesDestination then
      ResultKind.untracked
    else if destination.isList then
      ResultKind.list
    else if destination.isSet then
      ResultKind.set
    else
      ResultKind.untracked
  { runtime := runtime, aliasesDestination := aliasesDestination, resultKind := resultKind }

end ParserProofs.ToCollectionRewrite
