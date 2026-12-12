import ParserProofs.StdlibRuntimeSupport

namespace ParserProofs.Tests

open ParserProofs

def mk (cls tc : Nat) (types : Array Nat := #[]) (flags : Nat := 0) : STLine :=
  ⟨cls, tc, types, flags⟩

def c0 : STLine := mk 0 0 #[] 2  -- content line, prologue-tolerated flag irrelevant outside prologue
def cb : STLine := mk 0 0        -- plain content line

-- minimal valid template: file, header, body, content.
example : (match stScan [mk 1 1 #[0], mk 2 0, mk 3 0, cb] with | .inl _ => true | _ => false) = true := by native_decide

-- success roles: content in body section is role 2.
example : (match stScan [mk 1 1 #[0], mk 2 0, mk 3 0, cb] with
  | .inl plan => plan.roles == [0, 0, 0, 2]
  | _ => false) = true := by native_decide

-- header content is role 1.
example : (match stScan [mk 1 1 #[0], mk 2 0, cb, mk 3 0] with
  | .inl plan => plan.roles == [0, 0, 1, 0]
  | _ => false) = true := by native_decide

-- missing body section: EOF error.
example : (stScan [mk 1 1 #[0], mk 2 0]) = .inr .eofMissingSections := by native_decide

-- unterminated conditional: EOF error.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0]]) = .inr .eofUnterminated := by native_decide

-- nested conditional fails at line 3 with reason 6.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], mk 4 1 #[0]]) = .inr (.at 4 6) := by native_decide

-- double else fails.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], mk 6 0, mk 6 0]) = .inr (.at 5 8) := by native_decide

-- unexpected end fails.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 7 0]) = .inr (.at 3 9) := by native_decide

-- unknown type in only fails with reason 7.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[1]]) = .inr (.at 3 7) := by native_decide

-- else flips the condition: body line after else keeps inverted snapshot.
example : (match stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], cb, mk 6 0, cb, mk 7 0] with
  | .inl plan =>
    plan.conds == [(0, 0), (0, 0), (0, 0), (1, 1), (0, 0), (1, 0), (0, 0)]
  | _ => false) = true := by native_decide

-- non-directive content in prologue: tolerated when empty/comment (flag 2).
example : (match stScan [mk 0 0 #[] 2, mk 1 1 #[0], mk 3 0] with | .inl _ => true | _ => false) = true := by native_decide

-- non-tolerated content in prologue fails with reason 2.
example : (stScan [cb, mk 1 1 #[0], mk 3 0]) = .inr (.at 1 2) := by native_decide

-- header before any file fails with reason 5.
example : (stScan [mk 2 0]) = .inr (.at 1 5) := by native_decide

-- empty directive fails with reason 3.
example : (stScan [mk 1 1 #[0], mk 9 0]) = .inr (.at 2 3) := by native_decide

-- bad placeholder in body content fails with reason 1.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 0 0 #[] 1]) = .inr (.at 3 1) := by native_decide

-- file without types fails with reason 4.
example : (stScan [mk 1 0, mk 3 0]) = .inr (.at 1 4) := by native_decide

-- known types across multiple file directives accumulate.
example : (match stScan [mk 1 1 #[0], mk 1 1 #[1], mk 3 0, mk 4 1 #[1], mk 7 0] with | .inl _ => true | _ => false) = true := by native_decide

end ParserProofs.Tests
