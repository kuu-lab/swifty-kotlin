/-
Record-shaped inline expansion budget state machine for the generated word
binding. Input is the flat encoding: opcode at 0, limits at 1-4, state at 5-6,
operation arguments at 7-12, ancestry count at 13, ancestry words from 14.
Output is the per-opcode result words; invalid inputs yield valid = 0.
-/
import ParserProofs.InlineExpansionBudget

namespace ParserProofs.Runtime.InlineExpansionBudget

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def natAt (values : Array UInt64) (index : Nat) : Nat :=
  (inputAt values index).toNat

private def boolWord (value : Bool) : UInt64 :=
  if value then 1 else 0

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 14 || natAt values 13 + 14 != values.size then ⟨0, #[]⟩ else
  let limits : ParserProofs.InlineExpansionBudget.Limits := {
    work := natAt values 1
    instructions := natAt values 2
    expressions := natAt values 3
    nesting := natAt values 4
  }
  let ancestry := ((values.toList.drop 14).map UInt64.toNat)
  let state : ParserProofs.InlineExpansionBudget.State := {
    work := natAt values 5
    nesting := natAt values 6
    ancestry := ancestry
    inlineSymbols := []
  }
  let expressionDelta := natAt values 7
  match natAt values 0 with
  | 0 =>
    let result := ParserProofs.InlineExpansionBudget.consumeWork limits state (natAt values 11) expressionDelta
    ⟨1, #[boolWord result.1, UInt64.ofNat result.2.work]⟩
  | 1 =>
    let result := ParserProofs.InlineExpansionBudget.enter limits state (natAt values 8) (natAt values 9) (inputAt values 10 != 0) expressionDelta
    ⟨1, #[boolWord result.accepted, UInt64.ofNat result.state.work, UInt64.ofNat result.state.nesting]⟩
  | 2 =>
    let result := ParserProofs.InlineExpansionBudget.leave state
    ⟨1, #[boolWord (natAt values 13 != 0), UInt64.ofNat result.nesting]⟩
  | 3 =>
    ⟨1, #[boolWord (ParserProofs.InlineExpansionBudget.permitsOutput limits (natAt values 11) expressionDelta)]⟩
  | 4 =>
    ⟨1, #[boolWord (ParserProofs.InlineExpansionBudget.permitsAdditional limits (natAt values 11) (natAt values 12) expressionDelta)]⟩
  | _ => ⟨0, #[]⟩

end ParserProofs.Runtime.InlineExpansionBudget
