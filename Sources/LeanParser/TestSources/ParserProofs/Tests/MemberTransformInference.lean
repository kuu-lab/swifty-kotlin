import ParserProofs.MemberPropertyToTransform
import ParserProofs.Runtime.MemberPropertyToTransform

namespace ParserProofs.Tests.MemberTransformInference

open ParserProofs.MemberTransformInference

example : encodePlan [.flatMapSequenceNonNull, .flatMapIterableNonNull, .flatMapAny] = 197121 := by rfl
example : encodePlan [.firstNotNullNullableExpected, .firstNotNullFallback] = 1284 := by rfl
example : decide 2 false false false false false true = 1 := by rfl
example : decide 2 false false false false true true = 0 := by rfl
example : decide 0 true true true true false false = 197121 := by rfl

end ParserProofs.Tests.MemberTransformInference

namespace ParserProofs.Tests.MemberTransformInferenceFFI

open ParserProofs.Runtime.MemberTransformInferenceFFI

example (input : Input) :
    (run input).decision =
      compute input.operation input.expectedUseful input.expectedSequence input.iterableAvailable
        input.sequenceAvailable input.isFallback input.emittedError := rfl

end ParserProofs.Tests.MemberTransformInferenceFFI
