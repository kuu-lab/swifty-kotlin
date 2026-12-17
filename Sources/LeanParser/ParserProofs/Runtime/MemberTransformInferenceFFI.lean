import ParserProofs.MemberPropertyToTransform

namespace ParserProofs.Runtime.MemberTransformInferenceFFI

open ParserProofs.MemberTransformInference

@[export kswiftk_lean_member_transform_inference_compute]
def compute (operation expectedUseful expectedSequence iterableAvailable sequenceAvailable isFallback emittedError : UInt8) : UInt32 :=
  decide operation.toNat (expectedUseful != 0) (expectedSequence != 0) (iterableAvailable != 0)
    (sequenceAvailable != 0) (isFallback != 0) (emittedError != 0)

end ParserProofs.Runtime.MemberTransformInferenceFFI
