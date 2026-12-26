import ParserProofs.FoldAccumulator
import ParserProofs.CollectionCallToMember
import ParserProofs.SequenceCallPlans

section

/-! ## FoldAccumulator -/

namespace ParserProofs.Tests.FoldAccumulator

open ParserProofs.FoldAccumulator

example : shouldRetryWithExpected
    #[classKind, classKind, nothingKind, 0, classKind, classKind, 0, 0] 4 false = true := by
  decide +kernel

example : shouldRetryWithExpected #[classKind, nothingKind, classKind, nothingKind] 2 false =
    false := by decide +kernel

example : shouldRetryWithExpected #[classKind, nothingKind, 0] 2 false = false := by decide +kernel

example : shouldRetryWithExpected #[nothingKind, classKind, 0] 1 false = false := by decide +kernel

end ParserProofs.Tests.FoldAccumulator

end

section

/-! ## ToCollectionRewrite -/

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

end

section

/-! ## WindowedTransformBridgePlan -/

namespace ParserProofs.Tests.WindowedTransformBridgePlan

open ParserProofs

example : planWindowedTransformBridge #[false, true] =
    some ⟨1, none, none, none⟩ := by decide

example : planWindowedTransformBridge #[false, true, false, true, false] =
    some ⟨3, some 1, some 2, some 4⟩ := by decide

example : planWindowedTransformBridge #[false, false, true] =
    some ⟨2, some 1, none, none⟩ := by decide

example : planWindowedTransformBridge #[false, false] = none := by decide

example : planWindowedTransformBridge #[true, false] = none := by decide

example : planWindowedTransformBridge #[false, false, false, false, true] = none := by decide

end ParserProofs.Tests.WindowedTransformBridgePlan

end
