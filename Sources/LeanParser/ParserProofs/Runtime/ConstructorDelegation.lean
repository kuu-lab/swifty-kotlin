/-
Record-shaped constructor delegation diagnostic plan for the generated scan binding.
Input words are the delegation kind codes with hasPrimarySyntax/hasSuperclass as
fixed parameters. Diagnostics are emitted as byte codes in the trailing array.
-/
import ParserProofs.ConstructorDelegation

namespace ParserProofs.Runtime.ConstructorDelegation

open ParserProofs.ConstructorDelegation

structure Input where
  words : Array UInt64
  hasPrimarySyntax : UInt64
  hasSuperclass : UInt64

structure Result where
  diagnostics : Array UInt64

private def decodeKind (code : UInt64) : DelegationKind :=
  match code.toNat with
  | 1 => .thisCall
  | 2 => .superCall
  | _ => .omitted

private def encodeDiagnostic (diagnostic : DelegationDiagnostic) : UInt64 :=
  match diagnostic with
  | .none => 0
  | .missingSuperclass => 1
  | .delegationCycle => 2

-- @describe word
def run (input : Input) : Result :=
  let kinds := input.words.toList.map decodeKind
  ⟨((diagnosticPlan (input.hasPrimarySyntax != 0) (input.hasSuperclass != 0) kinds).map encodeDiagnostic).toArray⟩

end ParserProofs.Runtime.ConstructorDelegation
