import ParserProofs.Runtime.PoolPlacement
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
