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
