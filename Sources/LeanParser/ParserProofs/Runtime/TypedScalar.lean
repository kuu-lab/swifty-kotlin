import ParserProofs.Runtime.FlatStringReturn
import ParserProofs.Runtime.SuspendConversion
import ParserProofs.Runtime.SubtypeDecomposition
import ParserProofs.Runtime.SubstituteNullability
import ParserProofs.Runtime.NullAssertPlan
import ParserProofs.Runtime.CoroutineResumePlan
import ParserProofs.Runtime.SafeMemberCall
import ParserProofs.Runtime.NominalAlignment
import ParserProofs.Runtime.ProjectionSubtype
import ParserProofs.Runtime.NullabilitySubtype
import ParserProofs.Runtime.LubNullability
import ParserProofs.Runtime.GlbDecision
import ParserProofs.Runtime.CaptureVariance
namespace ParserProofs.Runtime.CaptureVariance
@[inline] private def packScalar (result : ParserProofs.Runtime.CaptureVariance.ComposeResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_56628913fce86da9_compute]
def scalar (outer : UInt8) (inner : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.CaptureVariance.run { outer := outer, inner := inner })} from by
    unfold ParserProofs.Runtime.CaptureVariance.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.CaptureVariance
namespace ParserProofs.Runtime.GlbDecision
@[inline] private def packScalar (result : ParserProofs.Runtime.GlbDecision.DecisionResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_f74c627c79b6e02c_compute]
def scalar (isEmpty : UInt8) (allEqual : UInt8) (containsNothing : UInt8) (containsNullableNothing : UInt8) (nullableNothingSubsumesAll : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.GlbDecision.run { isEmpty := isEmpty, allEqual := allEqual, containsNothing := containsNothing, containsNullableNothing := containsNullableNothing, nullableNothingSubsumesAll := nullableNothingSubsumesAll })} from by
    unfold ParserProofs.Runtime.GlbDecision.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.GlbDecision
namespace ParserProofs.Runtime.LubNullability
@[inline] private def packScalar (result : ParserProofs.Runtime.LubNullability.DecisionResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_8341ac612a0e6e62_compute]
def scalar (anyMarked : UInt8) (anyCapable : UInt8) (baseCapable : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.LubNullability.run { anyMarked := anyMarked, anyCapable := anyCapable, baseCapable := baseCapable })} from by
    unfold ParserProofs.Runtime.LubNullability.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.LubNullability
namespace ParserProofs.Runtime.NullabilitySubtype
@[inline] private def packScalar (result : ParserProofs.Runtime.NullabilitySubtype.DecisionResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_a029d424e5b0ace3_compute]
def scalar (lhs : UInt8) (rhs : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.NullabilitySubtype.run { lhs := lhs, rhs := rhs })} from by
    unfold ParserProofs.Runtime.NullabilitySubtype.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.NullabilitySubtype
namespace ParserProofs.Runtime.ProjectionSubtype
@[inline] private def packScalar (result : ParserProofs.Runtime.ProjectionSubtype.DecisionResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_7a4d262cd1d9fdfa_compute]
def scalar (lhs : UInt8) (rhs : UInt8) (oracleForward : UInt8) (oracleBackward : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.ProjectionSubtype.run { lhs := lhs, rhs := rhs, oracleForward := oracleForward, oracleBackward := oracleBackward })} from by
    unfold ParserProofs.Runtime.ProjectionSubtype.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.ProjectionSubtype
namespace ParserProofs.Runtime.NominalAlignment
@[inline] private def packScalar (result : ParserProofs.Runtime.NominalAlignment.DecisionResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_7afc8381eecaab44_compute]
def scalar (nullabilityOk : UInt8) (sameSymbol : UInt8) (reachable : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.NominalAlignment.run { nullabilityOk := nullabilityOk, sameSymbol := sameSymbol, reachable := reachable })} from by
    unfold ParserProofs.Runtime.NominalAlignment.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.NominalAlignment
namespace ParserProofs.Runtime.SafeMemberCall
@[inline] private def packScalar (result : ParserProofs.Runtime.SafeMemberCall.StrategyResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_0d76e5d8c4e6e7a9_compute]
def scalar (lateinitForm : UInt8) (scopeFunction : UInt8) (noArgs : UInt8) (constCallee : UInt8) (receiverNonNullable : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.SafeMemberCall.run { lateinitForm := lateinitForm, scopeFunction := scopeFunction, noArgs := noArgs, constCallee := constCallee, receiverNonNullable := receiverNonNullable })} from by
    unfold ParserProofs.Runtime.SafeMemberCall.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.SafeMemberCall
namespace ParserProofs.Runtime.CoroutineResumePlan
@[inline] private def packScalar (result : ParserProofs.Runtime.CoroutineResumePlan.ResumeScalarResult) : UInt64 :=
  result.needsDispatcherEntry.toUInt64 ||| (result.exceptionRoute.toUInt64 <<< 8) ||| (result.skipCancellationCheck.toUInt64 <<< 16) ||| (result.slotSource.toUInt64 <<< 24)
@[export kswiftk_scalar_73464cb425e5a7cf_compute]
def scalar (isFirstBlock : UInt8) (hasTransition : UInt8) (hasThrownResultSlot : UInt8) (isMutexAcquisition : UInt8) (hasOverrideSlot : UInt8) (hasPlanSlot : UInt8) : UInt64 :=
  (show {word : UInt64 // word = packScalar (ParserProofs.Runtime.CoroutineResumePlan.run { isFirstBlock := isFirstBlock, hasTransition := hasTransition, hasThrownResultSlot := hasThrownResultSlot, isMutexAcquisition := isMutexAcquisition, hasOverrideSlot := hasOverrideSlot, hasPlanSlot := hasPlanSlot })} from by
    unfold ParserProofs.Runtime.CoroutineResumePlan.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.CoroutineResumePlan
namespace ParserProofs.Runtime.NullAssertPlan
@[inline] private def packScalar (result : ParserProofs.Runtime.NullAssertPlan.NullAssertScalarResult) : UInt32 :=
  result.probeRoute.toUInt32 ||| (result.resultRoute.toUInt32 <<< 8)
@[export kswiftk_scalar_4ec81eaaca971c84_compute]
def scalar (probeCannotBeNull : UInt8) (hasMessage : UInt8) (hasPrimitiveUnbox : UInt8) (hasValueClassUnbox : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.NullAssertPlan.run { probeCannotBeNull := probeCannotBeNull, hasMessage := hasMessage, hasPrimitiveUnbox := hasPrimitiveUnbox, hasValueClassUnbox := hasValueClassUnbox })} from by
    unfold ParserProofs.Runtime.NullAssertPlan.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.NullAssertPlan
namespace ParserProofs.Runtime.SubstituteNullability
@[inline] private def packScalar (result : ParserProofs.Runtime.SubstituteNullability.SubstScalarResult) : UInt16 :=
  result.outcome.toUInt16
@[export kswiftk_scalar_4dae71c30d2e8441_compute]
def scalar (hasCapture : UInt8) (hasEntry : UInt8) (nullability : UInt8) (concreteNullable : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.SubstituteNullability.run { hasCapture := hasCapture, hasEntry := hasEntry, nullability := nullability, concreteNullable := concreteNullable })} from by
    unfold ParserProofs.Runtime.SubstituteNullability.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.SubstituteNullability
namespace ParserProofs.Runtime.SubtypeDecomposition
@[inline] private def packScalar (result : ParserProofs.Runtime.SubtypeDecomposition.DecompScalarResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_813a1d17ee4a8155_compute]
def scalar (rightIsNullable : UInt8) (shape : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.SubtypeDecomposition.run { rightIsNullable := rightIsNullable, shape := shape })} from by
    unfold ParserProofs.Runtime.SubtypeDecomposition.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.SubtypeDecomposition
namespace ParserProofs.Runtime.SuspendConversion
@[inline] private def packScalar (result : ParserProofs.Runtime.SuspendConversion.ConversionScalarResult) : UInt16 :=
  result.tag.toUInt16
@[export kswiftk_scalar_33e5142dd43d9058_compute]
def scalar (targetIsSuspendFunction : UInt8) (kind : UInt8) (isSuspend : UInt8) (nonNull : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.SuspendConversion.run { targetIsSuspendFunction := targetIsSuspendFunction, kind := kind, isSuspend := isSuspend, nonNull := nonNull })} from by
    unfold ParserProofs.Runtime.SuspendConversion.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.SuspendConversion
namespace ParserProofs.Runtime.FlatStringReturn
@[inline] private def packScalar (result : ParserProofs.Runtime.FlatStringReturn.RestoreScalarResult) : UInt16 :=
  result.mode.toUInt16
@[export kswiftk_scalar_f0f174bb538a2312_compute]
def scalar (resultIsAggregate : UInt8) (bridgeable : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.FlatStringReturn.run { resultIsAggregate := resultIsAggregate, bridgeable := bridgeable })} from by
    unfold ParserProofs.Runtime.FlatStringReturn.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.FlatStringReturn
