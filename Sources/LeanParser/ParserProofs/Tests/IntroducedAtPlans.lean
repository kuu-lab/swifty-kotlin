import ParserProofs.IntroducedAtPlans

namespace ParserProofs.Tests.IntroducedAtPlans

open ParserProofs.IntroducedAtPlans

example : overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩] 2 false =
  [⟨[0], true⟩, ⟨[0,1], true⟩] := by native_decide

example : overloadPlans [⟨0,true,false⟩, ⟨1,true,false⟩, ⟨2,true,false⟩, ⟨0,false,false⟩] 2 false =
  [⟨[0,3], true⟩, ⟨[0,1,3], true⟩] := by native_decide

example : overloadPlans [⟨0,false,false⟩, ⟨1,true,false⟩, ⟨0,true,false⟩] 1 true =
  [⟨[0,1], false⟩, ⟨[0], false⟩] := by native_decide

example : overloadPlans [⟨1,true,true⟩] 1 false = [] := by native_decide

end ParserProofs.Tests.IntroducedAtPlans
