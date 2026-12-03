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
