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

-- Keep boundary checks for the same variance runtime module together.
namespace ParserProofs.Tests.TypeVarianceTransport

open ParserProofs.Runtime

-- Missing slots, variance tags, and the last-write order of duplicate variables.
#guard (LiftedTypeArgumentSubstitutionFFI.run ⟨#[3, 7, 0xffffffffffffffff, 7, 1, 0x300000001,
  0x200000002]⟩).pairs == #[7, 1, 7, 2]
#guard !(LiftedTypeArgumentSubstitutionFFI.run ⟨#[0xffffffffffffffff]⟩).valid
#guard !(LiftedTypeArgumentSubstitutionFFI.run ⟨#[1, 0x100000000, 0]⟩).valid
#guard !(LiftedTypeArgumentSubstitutionFFI.run ⟨#[0, 0x400000000]⟩).valid

example : (CapturedUpperBound.run ⟨⟨#[]⟩, 0⟩).code = 1 := by decide
example : (CapturedUpperBound.run ⟨⟨#[4]⟩, 1⟩).code = 1 := by decide
example : (CapturedUpperBound.run ⟨⟨#[4]⟩, 2⟩).code = 0 := by decide
example : (CapturedUpperBound.run ⟨⟨#[4]⟩, 255⟩).code = 0 := by decide
example : (CapturedUpperBound.run ⟨⟨#[5]⟩, 1⟩).code = 2 := by decide
example : (CapturedUpperBound.run ⟨⟨#[0]⟩, 1⟩).code = 2 := by decide
example : (CapturedUpperBound.run ⟨⟨#[255]⟩, 1⟩).code = 2 := by decide

example : (TypeArgumentSubstitution.run ⟨⟨#[]⟩⟩).projection = 0 := by decide
example : (TypeArgumentSubstitution.run ⟨⟨#[0, 1, 2]⟩⟩).projection = 1 := by decide
example : (TypeArgumentSubstitution.run ⟨⟨#[2, 0, 3]⟩⟩).projection = 3 := by decide
example : (TypeArgumentSubstitution.run ⟨⟨#[3, 255]⟩⟩).projection = 255 := by decide

end ParserProofs.Tests.TypeVarianceTransport
