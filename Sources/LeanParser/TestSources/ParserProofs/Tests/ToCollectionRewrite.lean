import ParserProofs.ToCollectionRewrite

open ParserProofs.ToCollectionRewrite

private def receiver : ReceiverFacts :=
  { isList := false, isSet := false, isArray := false, isSequence := false }

private def listDestination : DestinationFacts :=
  { isList := true, isSet := false }

private def setDestination : DestinationFacts :=
  { isList := false, isSet := true }

theorem knownReceiverKindsSelectTheirRuntimeAndPreserveDestinationAlias :
    plan { receiver with isList := true } listDestination = ⟨.collection, true, .list⟩
    ∧ plan { receiver with isSet := true } setDestination = ⟨.collection, true, .set⟩
    ∧ plan { receiver with isArray := true } listDestination = ⟨.collection, true, .list⟩
    ∧ plan { receiver with isSequence := true } setDestination = ⟨.sequence, true, .set⟩ := by
  decide

theorem collectionRuntimeHasPriorityAndDestinationListHasPriority :
    plan { receiver with isArray := true, isSequence := true }
        { isList := true, isSet := true } = ⟨.collection, true, .list⟩ := by
  decide

theorem unrecognizedReceiverDoesNotProduceARewriteOrTrackedAlias :
    plan receiver listDestination = ⟨.none, false, .untracked⟩ := by
  decide

theorem recognizedReceiverWithOtherDestinationStillAliasesWithoutCollectionKind :
    plan { receiver with isSequence := true } { isList := false, isSet := false } =
      ⟨.sequence, true, .untracked⟩ := by
  decide
