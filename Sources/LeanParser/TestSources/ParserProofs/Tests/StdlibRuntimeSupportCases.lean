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

section

/-! ## StdlibTemplate -/

namespace ParserProofs.Tests

open ParserProofs

def mk (cls tc : Nat) (types : Array Nat := #[]) (flags : Nat := 0) : STLine :=
  ⟨cls, tc, types, flags⟩

def c0 : STLine := mk 0 0 #[] 2  -- content line, prologue-tolerated flag irrelevant outside prologue
def cb : STLine := mk 0 0        -- plain content line

-- minimal valid template: file, header, body, content.
example : (match stScan [mk 1 1 #[0], mk 2 0, mk 3 0, cb] with | .inl _ => true | _ => false) = true := by decide

-- success roles: content in body section is role 2.
example : (match stScan [mk 1 1 #[0], mk 2 0, mk 3 0, cb] with
  | .inl plan => plan.roles == [0, 0, 0, 2]
  | _ => false) = true := by decide

-- header content is role 1.
example : (match stScan [mk 1 1 #[0], mk 2 0, cb, mk 3 0] with
  | .inl plan => plan.roles == [0, 0, 1, 0]
  | _ => false) = true := by decide

-- missing body section: EOF error.
example : (stScan [mk 1 1 #[0], mk 2 0]) = .inr .eofMissingSections := by decide

-- unterminated conditional: EOF error.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0]]) = .inr .eofUnterminated := by decide +kernel

-- nested conditional fails at line 3 with reason 6.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], mk 4 1 #[0]]) = .inr (.at 4 6) := by decide +kernel

-- double else fails.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], mk 6 0, mk 6 0]) = .inr (.at 5 8) := by decide +kernel

-- unexpected end fails.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 7 0]) = .inr (.at 3 9) := by decide

-- unknown type in only fails with reason 7.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[1]]) = .inr (.at 3 7) := by decide +kernel

-- else flips the condition: body line after else keeps inverted snapshot.
example : (match stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], cb, mk 6 0, cb, mk 7 0] with
  | .inl plan =>
    plan.conds == [(0, 0), (0, 0), (0, 0), (1, 1), (0, 0), (1, 0), (0, 0)]
  | _ => false) = true := by decide +kernel

-- non-directive content in prologue: tolerated when empty/comment (flag 2).
example : (match stScan [mk 0 0 #[] 2, mk 1 1 #[0], mk 3 0] with | .inl _ => true | _ => false) = true := by decide

-- non-tolerated content in prologue fails with reason 2.
example : (stScan [cb, mk 1 1 #[0], mk 3 0]) = .inr (.at 1 2) := by decide

-- header before any file fails with reason 5.
example : (stScan [mk 2 0]) = .inr (.at 1 5) := by decide

-- empty directive fails with reason 3.
example : (stScan [mk 1 1 #[0], mk 9 0]) = .inr (.at 2 3) := by decide

-- bad placeholder in body content fails with reason 1.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 0 0 #[] 1]) = .inr (.at 3 1) := by decide

-- file without types fails with reason 4.
example : (stScan [mk 1 0, mk 3 0]) = .inr (.at 1 4) := by decide

-- known types across multiple file directives accumulate.
example : (match stScan [mk 1 1 #[0], mk 1 1 #[1], mk 3 0, mk 4 1 #[1], mk 7 0] with | .inl _ => true | _ => false) = true := by decide +kernel

end ParserProofs.Tests

end
