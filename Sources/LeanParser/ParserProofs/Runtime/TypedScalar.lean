import ParserProofs.Runtime.JVMMetadataParameterFlags
import ParserProofs.Runtime.JVMMetadataTypeAliasFlags
import ParserProofs.Runtime.JVMMetadataClassFlags
import ParserProofs.Runtime.JVMMetadataPropertyFlags
import ParserProofs.Runtime.JVMMetadataMethodFlags
import ParserProofs.Runtime.JVMInverseBranch
import ParserProofs.Runtime.AccessorVisibility
import ParserProofs.Runtime.ThrownChannelPlan
import ParserProofs.Runtime.BinaryRightAssociative
import ParserProofs.Runtime.AnnotationUseSiteTarget
import ParserProofs.Runtime.BinaryPrecedence
import ParserProofs.Runtime.BinaryOperator
import ParserProofs.Runtime.ExpressionStart
import ParserProofs.Runtime.OverrideVisibility
import ParserProofs.Runtime.JVMMetadataMemberSignature
import ParserProofs.Runtime.JVMNarrowingOpcode
import ParserProofs.Runtime.JVMAnnotationPrimitive
import ParserProofs.Runtime.JVMNumericConversion
import ParserProofs.Runtime.IntegerNarrowing
import ParserProofs.Runtime.JVMReifiedType
import ParserProofs.Runtime.ReifiedPatchPlan
import ParserProofs.Runtime.DiagnosticOverflow
import ParserProofs.Runtime.PoolPlacement
import ParserProofs.Runtime.EnumEntriesRewrite
import ParserProofs.Runtime.ExternalCalleeNames
import ParserProofs.Runtime.SymbolRecognition
import ParserProofs.Runtime.ValueClassReadPlan
import ParserProofs.Runtime.PhysicalFieldIndex
import ParserProofs.Runtime.PhysicalRepr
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
namespace ParserProofs.Runtime.PhysicalRepr
@[inline] private def packScalar (result : ParserProofs.Runtime.PhysicalRepr.ReprResult) : UInt16 :=
  result.repr.toUInt16
@[export kswiftk_scalar_650fa94cb614331c_compute]
def scalar (isStringStruct : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.PhysicalRepr.run { isStringStruct := isStringStruct })} from by
    unfold ParserProofs.Runtime.PhysicalRepr.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.PhysicalRepr
namespace ParserProofs.Runtime.PhysicalFieldIndex
@[inline] private def packScalar (result : ParserProofs.Runtime.PhysicalFieldIndex.FieldIndexResult) : UInt16 :=
  result.index.toUInt16
@[export kswiftk_scalar_2b70f69b6c02194e_compute]
def scalar (field : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.PhysicalFieldIndex.run { field := field })} from by
    unfold ParserProofs.Runtime.PhysicalFieldIndex.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.PhysicalFieldIndex
namespace ParserProofs.Runtime.ValueClassReadPlan
@[inline] private def packScalar (result : ParserProofs.Runtime.ValueClassReadPlan.ReadPlanResult) : UInt32 :=
  result.action.toUInt32 ||| (result.usesZeroClassID.toUInt32 <<< 8)
@[export kswiftk_scalar_0efb9ed278b0d33f_compute]
def scalar (executingConstructorThis : UInt8) (valueClassReceiver : UInt8) (nullableUnderlyingReceiver : UInt8) (nullableUnderlyingRepresentation : UInt8) (primitivePayloadUnbox : UInt8) (nullableReferenceBackedReceiver : UInt8) (nonNullValueClassReceiver : UInt8) (receiverAlreadyRawPayload : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.ValueClassReadPlan.run { executingConstructorThis := executingConstructorThis, valueClassReceiver := valueClassReceiver, nullableUnderlyingReceiver := nullableUnderlyingReceiver, nullableUnderlyingRepresentation := nullableUnderlyingRepresentation, primitivePayloadUnbox := primitivePayloadUnbox, nullableReferenceBackedReceiver := nullableReferenceBackedReceiver, nonNullValueClassReceiver := nonNullValueClassReceiver, receiverAlreadyRawPayload := receiverAlreadyRawPayload })} from by
    unfold ParserProofs.Runtime.ValueClassReadPlan.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.ValueClassReadPlan
namespace ParserProofs.Runtime.SymbolRecognition
@[inline] private def packScalar (result : ParserProofs.Runtime.SymbolRecognition.RecognitionResult) : UInt32 :=
  result.matched.toUInt32 ||| (result.consumed.toUInt32 <<< 8) ||| (result.symbolCode.toUInt32 <<< 16)
@[export kswiftk_scalar_4972c4aa81fceaa9_compute]
def scalar (first : UInt8) (second : UInt8) (third : UInt8) (fourth : UInt8) (fifth : UInt8) (count : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.SymbolRecognition.run { first := first, second := second, third := third, fourth := fourth, fifth := fifth, count := count })} from by
    unfold ParserProofs.Runtime.SymbolRecognition.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.SymbolRecognition
namespace ParserProofs.Runtime.ExternalCalleeNames
@[inline] private def packScalar (result : ParserProofs.Runtime.ExternalCalleeNames.AliasResult) : UInt16 :=
  result.alias.toUInt16
@[export kswiftk_scalar_ced5abede17e171a_compute]
def scalar (kind : UInt8) (hasValidResolvedSymbol : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.ExternalCalleeNames.run { kind := kind, hasValidResolvedSymbol := hasValidResolvedSymbol })} from by
    unfold ParserProofs.Runtime.ExternalCalleeNames.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.ExternalCalleeNames
namespace ParserProofs.Runtime.EnumEntriesRewrite
@[inline] private def packScalar (result : ParserProofs.Runtime.EnumEntriesRewrite.Result) : UInt16 :=
  result.eligible.toUInt16
@[export kswiftk_scalar_1c915984274bedb4_compute]
def scalar (isProperty : UInt8) (hasEntriesName : UInt8) (isSynthetic : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.EnumEntriesRewrite.run { isProperty := isProperty, hasEntriesName := hasEntriesName, isSynthetic := isSynthetic })} from by
    unfold ParserProofs.Runtime.EnumEntriesRewrite.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.EnumEntriesRewrite
namespace ParserProofs.Runtime.PoolPlacement
@[inline] private def packScalar (result : ParserProofs.Runtime.PoolPlacement.Result) : UInt32 :=
  result.index.toUInt32 ||| (result.slots.toUInt32 <<< 16)
@[export kswiftk_scalar_02719ffed554c847_compute]
def scalar (occupied : UInt16) (existing : UInt16) (tag : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.PoolPlacement.run { occupied := occupied, existing := existing, tag := tag })} from by
    unfold ParserProofs.Runtime.PoolPlacement.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.PoolPlacement
namespace ParserProofs.Runtime.DiagnosticOverflow
@[inline] private def packScalar (result : ParserProofs.Runtime.DiagnosticOverflow.Result) : UInt16 :=
  result.action.toUInt16
@[export kswiftk_scalar_11055e562f16a978_compute]
def scalar (hasNotice : UInt8) (noticeIsError : UInt8) (droppedIsError : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.DiagnosticOverflow.run { hasNotice := hasNotice, noticeIsError := noticeIsError, droppedIsError := droppedIsError })} from by
    unfold ParserProofs.Runtime.DiagnosticOverflow.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.DiagnosticOverflow
namespace ParserProofs.Runtime.ReifiedPatchPlan
@[inline] private def packScalar (result : ParserProofs.Runtime.ReifiedPatchPlan.DecisionResult) : UInt16 :=
  result.action.toUInt16
@[export kswiftk_scalar_a6de0589930470a3_compute]
def scalar (operation : UInt8) (placeholderOpcode : UInt8) (dimensions : UInt8) (hasTypeArgument : UInt8) (typeNullable : UInt8) (markerNullable : UInt8) (classCheckSupported : UInt8) (stackMapHasNull : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.ReifiedPatchPlan.run { operation := operation, placeholderOpcode := placeholderOpcode, dimensions := dimensions, hasTypeArgument := hasTypeArgument, typeNullable := typeNullable, markerNullable := markerNullable, classCheckSupported := classCheckSupported, stackMapHasNull := stackMapHasNull })} from by
    unfold ParserProofs.Runtime.ReifiedPatchPlan.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.ReifiedPatchPlan
namespace ParserProofs.Runtime.JVMReifiedType
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMReifiedType.DecisionResult) : UInt16 :=
  result.step.toUInt16
@[export kswiftk_scalar_9c02b17ea4dbc018_compute]
def scalar (shape : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.JVMReifiedType.run { shape := shape })} from by
    unfold ParserProofs.Runtime.JVMReifiedType.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMReifiedType
namespace ParserProofs.Runtime.IntegerNarrowing
@[inline] private def packScalar (result : ParserProofs.Runtime.IntegerNarrowing.Result) : UInt32 :=
  result.plan.toUInt32
@[export kswiftk_scalar_0d8662100e79fff0_compute]
def scalar (operation : UInt8) (resultKind : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.IntegerNarrowing.run { operation := operation, resultKind := resultKind })} from by
    unfold ParserProofs.Runtime.IntegerNarrowing.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.IntegerNarrowing
namespace ParserProofs.Runtime.JVMNumericConversion
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMNumericConversion.Result) : UInt64 :=
  result.plan.toUInt64
@[export kswiftk_scalar_058966ac12a1be76_compute]
def scalar (sourceTag : UInt8) (targetTag : UInt8) : UInt64 :=
  (show {word : UInt64 // word = packScalar (ParserProofs.Runtime.JVMNumericConversion.run { sourceTag := sourceTag, targetTag := targetTag })} from by
    unfold ParserProofs.Runtime.JVMNumericConversion.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMNumericConversion
namespace ParserProofs.Runtime.JVMAnnotationPrimitive
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMAnnotationPrimitive.Result) : UInt16 :=
  result.decision.toUInt16
@[export kswiftk_scalar_a97fa3441ed64440_compute]
def scalar (sourceTag : UInt8) (targetTag : UInt8) (isTaggedIntegral : UInt8) (intBits : UInt32) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.JVMAnnotationPrimitive.run { sourceTag := sourceTag, targetTag := targetTag, isTaggedIntegral := isTaggedIntegral, intBits := intBits })} from by
    unfold ParserProofs.Runtime.JVMAnnotationPrimitive.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMAnnotationPrimitive
namespace ParserProofs.Runtime.JVMNarrowingOpcode
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMNarrowingOpcode.Result) : UInt16 :=
  result.opcode.toUInt16
@[export kswiftk_scalar_f420f4945be3ca8a_compute]
def scalar (tag : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.JVMNarrowingOpcode.run { tag := tag })} from by
    unfold ParserProofs.Runtime.JVMNarrowingOpcode.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMNarrowingOpcode
namespace ParserProofs.Runtime.JVMMetadataMemberSignature
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMMetadataMemberSignature.Result) : UInt16 :=
  result.eligibility.toUInt16
@[export kswiftk_scalar_fead6aa751eadcd5_compute]
def scalar (flags : UInt32) (hasReceiver : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.JVMMetadataMemberSignature.run { flags := flags, hasReceiver := hasReceiver })} from by
    unfold ParserProofs.Runtime.JVMMetadataMemberSignature.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMMetadataMemberSignature
namespace ParserProofs.Runtime.OverrideVisibility
@[inline] private def packScalar (result : ParserProofs.Runtime.OverrideVisibility.Result) : UInt16 :=
  result.comparison.toUInt16
@[export kswiftk_scalar_1769727ea347ca6a_compute]
def scalar (child : UInt8) (base : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.OverrideVisibility.run { child := child, base := base })} from by
    unfold ParserProofs.Runtime.OverrideVisibility.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.OverrideVisibility
namespace ParserProofs.Runtime.ExpressionStart
@[inline] private def packScalar (result : ParserProofs.Runtime.ExpressionStart.Result) : UInt16 :=
  result.canStart.toUInt16
@[export kswiftk_scalar_030ccdf12575dd55_compute]
def scalar (token : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.ExpressionStart.run { token := token })} from by
    unfold ParserProofs.Runtime.ExpressionStart.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.ExpressionStart
namespace ParserProofs.Runtime.BinaryOperator
@[inline] private def packScalar (result : ParserProofs.Runtime.BinaryOperator.Result) : UInt16 :=
  result.operatorCode.toUInt16
@[export kswiftk_scalar_998a627192747edd_compute]
def scalar (token : UInt8) (identifier : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.BinaryOperator.run { token := token, identifier := identifier })} from by
    unfold ParserProofs.Runtime.BinaryOperator.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.BinaryOperator
namespace ParserProofs.Runtime.BinaryPrecedence
@[inline] private def packScalar (result : ParserProofs.Runtime.BinaryPrecedence.Result) : UInt16 :=
  result.precedence.toUInt16
@[export kswiftk_scalar_bed57f38e1b6e045_compute]
def scalar (op : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.BinaryPrecedence.run { op := op })} from by
    unfold ParserProofs.Runtime.BinaryPrecedence.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.BinaryPrecedence
namespace ParserProofs.Runtime.AnnotationUseSiteTarget
@[inline] private def packScalar (result : ParserProofs.Runtime.AnnotationUseSiteTarget.Result) : UInt16 :=
  result.site.toUInt16
@[export kswiftk_scalar_11f16bf41536e6ab_compute]
def scalar (category : UInt8) (target : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.AnnotationUseSiteTarget.run { category := category, target := target })} from by
    unfold ParserProofs.Runtime.AnnotationUseSiteTarget.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.AnnotationUseSiteTarget
namespace ParserProofs.Runtime.BinaryRightAssociative
@[inline] private def packScalar (result : ParserProofs.Runtime.BinaryRightAssociative.Result) : UInt16 :=
  result.rightAssociative.toUInt16
@[export kswiftk_scalar_ffbe6e3098eac370_compute]
def scalar (op : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.BinaryRightAssociative.run { op := op })} from by
    unfold ParserProofs.Runtime.BinaryRightAssociative.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.BinaryRightAssociative
namespace ParserProofs.Runtime.ThrownChannelPlan
@[inline] private def packScalar (result : ParserProofs.Runtime.ThrownChannelPlan.Result) : UInt16 :=
  result.planCode.toUInt16
@[export kswiftk_scalar_61f91f42219adc76_compute]
def scalar (hasSlot : UInt8) (hasResult : UInt8) (hasCopyTarget : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.ThrownChannelPlan.run { hasSlot := hasSlot, hasResult := hasResult, hasCopyTarget := hasCopyTarget })} from by
    unfold ParserProofs.Runtime.ThrownChannelPlan.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.ThrownChannelPlan
namespace ParserProofs.Runtime.AccessorVisibility
@[inline] private def packScalar (result : ParserProofs.Runtime.AccessorVisibility.Result) : UInt16 :=
  result.violations.toUInt16
@[export kswiftk_scalar_e5b213bf67313166_compute]
def scalar (property : UInt8) (getter : UInt8) (setter : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.AccessorVisibility.run { property := property, getter := getter, setter := setter })} from by
    unfold ParserProofs.Runtime.AccessorVisibility.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.AccessorVisibility
namespace ParserProofs.Runtime.JVMInverseBranch
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMInverseBranch.Result) : UInt16 :=
  result.inverse.toUInt16
@[export kswiftk_scalar_eb31efc109921687_compute]
def scalar (opcode : UInt8) : UInt16 :=
  (show {word : UInt16 // word = packScalar (ParserProofs.Runtime.JVMInverseBranch.run { opcode := opcode })} from by
    unfold ParserProofs.Runtime.JVMInverseBranch.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMInverseBranch
namespace ParserProofs.Runtime.JVMMetadataMethodFlags
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMMetadataMethodFlags.Result) : UInt32 :=
  result.flags.toUInt32
@[export kswiftk_scalar_4b203c10c26e28b0_compute]
def scalar (access : UInt16) (hasAccess : UInt8) (isPrivate : UInt8) (isInternal : UInt8) (isAbstract : UInt8) (hasAnnotations : UInt8) (isOperator : UInt8) (isInfix : UInt8) (isInline : UInt8) (isSuspend : UInt8) (isConstructor : UInt8) (isSecondary : UInt8) (isCustomAccessor : UInt8) (isInlineAccessor : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.JVMMetadataMethodFlags.run { access := access, hasAccess := hasAccess, isPrivate := isPrivate, isInternal := isInternal, isAbstract := isAbstract, hasAnnotations := hasAnnotations, isOperator := isOperator, isInfix := isInfix, isInline := isInline, isSuspend := isSuspend, isConstructor := isConstructor, isSecondary := isSecondary, isCustomAccessor := isCustomAccessor, isInlineAccessor := isInlineAccessor })} from by
    unfold ParserProofs.Runtime.JVMMetadataMethodFlags.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMMetadataMethodFlags
namespace ParserProofs.Runtime.JVMMetadataPropertyFlags
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMMetadataPropertyFlags.Result) : UInt32 :=
  result.flags.toUInt32 ||| (result.jvmFlags.toUInt32 <<< 16)
@[export kswiftk_scalar_556222424e1a5b2c_compute]
def scalar (getterAccess : UInt16) (isPrivate : UInt8) (isProtected : UInt8) (isInternal : UInt8) (isGetterAbstract : UInt8) (isConst : UInt8) (hasAnnotationsMethod : UInt8) (hasSetter : UInt8) (isLateinit : UInt8) (hasDelegate : UInt8) (isMovedFromInterfaceCompanion : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.JVMMetadataPropertyFlags.run { getterAccess := getterAccess, isPrivate := isPrivate, isProtected := isProtected, isInternal := isInternal, isGetterAbstract := isGetterAbstract, isConst := isConst, hasAnnotationsMethod := hasAnnotationsMethod, hasSetter := hasSetter, isLateinit := isLateinit, hasDelegate := hasDelegate, isMovedFromInterfaceCompanion := isMovedFromInterfaceCompanion })} from by
    unfold ParserProofs.Runtime.JVMMetadataPropertyFlags.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMMetadataPropertyFlags
namespace ParserProofs.Runtime.JVMMetadataClassFlags
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMMetadataClassFlags.Result) : UInt32 :=
  result.flags.toUInt32 ||| (result.jvmFlags.toUInt32 <<< 16)
@[export kswiftk_scalar_ccf23bf4dfda7c56_compute]
def scalar (access : UInt16) (isPrivate : UInt8) (isProtected : UInt8) (isInternal : UInt8) (isSealed : UInt8) (isInterface : UInt8) (hasAnnotations : UInt8) (isValue : UInt8) (isFunInterface : UInt8) (isData : UInt8) (isInner : UInt8) (isCompanion : UInt8) (isObject : UInt8) (isEnum : UInt8) (isAnnotation : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.JVMMetadataClassFlags.run { access := access, isPrivate := isPrivate, isProtected := isProtected, isInternal := isInternal, isSealed := isSealed, isInterface := isInterface, hasAnnotations := hasAnnotations, isValue := isValue, isFunInterface := isFunInterface, isData := isData, isInner := isInner, isCompanion := isCompanion, isObject := isObject, isEnum := isEnum, isAnnotation := isAnnotation })} from by
    unfold ParserProofs.Runtime.JVMMetadataClassFlags.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMMetadataClassFlags
namespace ParserProofs.Runtime.JVMMetadataTypeAliasFlags
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMMetadataTypeAliasFlags.Result) : UInt32 :=
  result.flags.toUInt32
@[export kswiftk_scalar_ef9cadea5e7b2f06_compute]
def scalar (isPrivate : UInt8) (isProtected : UInt8) (isInternal : UInt8) (hasAnnotations : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.JVMMetadataTypeAliasFlags.run { isPrivate := isPrivate, isProtected := isProtected, isInternal := isInternal, hasAnnotations := hasAnnotations })} from by
    unfold ParserProofs.Runtime.JVMMetadataTypeAliasFlags.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMMetadataTypeAliasFlags
namespace ParserProofs.Runtime.JVMMetadataParameterFlags
@[inline] private def packScalar (result : ParserProofs.Runtime.JVMMetadataParameterFlags.Result) : UInt32 :=
  result.flags.toUInt32
@[export kswiftk_scalar_e7e3d16be6bc1ff3_compute]
def scalar (usesInlineModifier : UInt8) (hasDefaultValue : UInt8) (hasAnnotations : UInt8) : UInt32 :=
  (show {word : UInt32 // word = packScalar (ParserProofs.Runtime.JVMMetadataParameterFlags.run { usesInlineModifier := usesInlineModifier, hasDefaultValue := hasDefaultValue, hasAnnotations := hasAnnotations })} from by
    unfold ParserProofs.Runtime.JVMMetadataParameterFlags.run
    try dsimp only
    first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val
end ParserProofs.Runtime.JVMMetadataParameterFlags
