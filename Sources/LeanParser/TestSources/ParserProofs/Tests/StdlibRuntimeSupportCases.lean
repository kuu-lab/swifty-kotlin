import ParserProofs.Runtime.StdlibRuntimeSupportRuntime
import ParserProofs.StdlibRuntimeSupport

section

open ParserProofs.Runtime.RuntimeArrayComponentFFI

#guard (run ⟨0x1ffffffff, 7⟩).element == some 0xffffffff
#guard (run ⟨0x280000000, 7⟩).element == some 0x80000000
#guard (run ⟨0x3ffffffff, 0xffffffff⟩).element == some 0xffffffff
#guard (run ⟨0x4ffffffff, 7⟩).element == some 7
#guard (run ⟨0xffffffffffffffff, 7⟩).element.isNone
#guard (run ⟨0, 7⟩).element.isNone

end

section

/-! ## RuntimeVariant -/

namespace ParserProofs.Tests.RuntimeVariant

open ParserProofs.RuntimeVariant

private def variant (category usage platform environment elements : Nat) : RVVariant :=
  { category, usage, platform, environment, elements }

-- Android (4+2) beats plain JVM (2) and omitted platform (1).
example : rvSelect #[variant 1 1 2 0 1, variant 1 1 1 1 2, variant 1 1 0 0 1] = some 1 := by decide

-- Omitted category/elements use their defaults; omitted platform is eligible.
example : rvSelect #[variant 0 1 0 0 0] = some 0 := by decide

-- Ties keep input order.
example : rvSelect #[variant 1 1 1 1 1, variant 1 1 1 1 2] = some 0 := by decide

-- Wrong usage/category/platform/elements are not candidates.
example : rvSelect #[variant 1 2 1 1 1, variant 2 1 1 1 1, variant 1 1 3 1 1, variant 1 1 1 1 3] = none := by
  decide

-- A standard JVM environment lowers the score but remains eligible.
example : rvSelect #[variant 1 1 2 2 1, variant 1 1 0 0 1] = some 0 := by decide

end ParserProofs.Tests.RuntimeVariant

end

section

/-! ## ValueClassReadPlan -/

set_option warningAsError true

namespace ParserProofs.ValueClassReadPlan.Tests

def sampleInput : Input :=
  { executingConstructorThis := false
    valueClassReceiver := true
    nullableUnderlyingReceiver := false
    nullableUnderlyingRepresentation := false
    primitivePayloadUnbox := true
    nullableReferenceBackedReceiver := true
    nonNullValueClassReceiver := true
    receiverAlreadyRawPayload := false }

#guard usesZeroClassID { sampleInput with receiverAlreadyRawPayload := true } == true

end ParserProofs.ValueClassReadPlan.Tests

end
