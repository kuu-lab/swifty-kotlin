import ParserProofs.Runtime.TypeVarianceBoundsRuntime

namespace ParserProofs.Tests.DestinationHOFBound

open ParserProofs.DestinationHOFBound

example : plan .mapTo false 1 .invariant .missing =
    ⟨.mutableCollection, 1, .useProjection, .unused⟩ := by
  decide

example : plan .mapKeysTo false 2 .out .«in» =
    ⟨.mutableMap, 2, .useProjection, .useProjection⟩ := by
  decide

example : plan .mapValuesTo false 1 .invariant .missing =
    ⟨.mutableMap, 2, .nothing, .nothing⟩ := by
  decide

example : plan .filterTo true 2 .star .out =
    ⟨.mutableMap, 2, .nothing, .useProjection⟩ := by
  decide

example : plan .filterTo false 1 .star .missing =
    ⟨.mutableCollection, 1, .nothing, .unused⟩ := by
  decide

example : plan .filterIndexedTo true 2 .invariant .out =
    ⟨.mutableCollection, 1, .useProjection, .unused⟩ := by
  decide

example : (ParserProofs.Runtime.DestinationHOFBound.run ⟨8, false, 2, 0, 0⟩).valid = false := by
  rfl

end ParserProofs.Tests.DestinationHOFBound
