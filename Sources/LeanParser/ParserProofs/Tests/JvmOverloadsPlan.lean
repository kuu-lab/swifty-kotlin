import ParserProofs.SemaObjectsVisibility

namespace ParserProofs.Tests.JvmOverloadsPlan

open ParserProofs.JvmOverloadsPlan

example : overloadPlans [1,0,1,0,1] =
  [⟨[0,1,2,3], [4]⟩, ⟨[0,1,3], [2,4]⟩, ⟨[1,3], [0,2,4]⟩] := by decide

example : overloadPlans [0,1,0,1,0] =
  [⟨[0,1,2,4], [3]⟩, ⟨[0,2,4], [1,3]⟩] := by decide

example : encodeOverloadPlans [1,0,1] =
  [2, 2,1, 0,1, 2, 1,2, 1, 0,2] := by decide

theorem wrapper_streams_have_encoded_lengths :
    (encodeOverloadPlans [1,0,1,0,1]).head! = 3 ∧
    (encodeOverloadPlans [0,0,0]).head! = 0 := by
  decide

end ParserProofs.Tests.JvmOverloadsPlan
