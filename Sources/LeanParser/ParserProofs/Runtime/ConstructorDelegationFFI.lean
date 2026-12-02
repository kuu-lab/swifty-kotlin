import ParserProofs.ConstructorDelegation

namespace ParserProofs.Runtime.ConstructorDelegationFFI

open ParserProofs.ConstructorDelegation

@[extern "kswiftk_lean_constructor_delegation_read_kind"]
opaque readKind (context : USize) (index : UInt64) : UInt8

@[extern "kswiftk_lean_constructor_delegation_write_diagnostic"]
opaque writeDiagnostic (context : USize) (diagnostic : UInt8) : IO Unit

def decodeKind (code : UInt8) : DelegationKind :=
  match code.toNat with
  | 1 => .thisCall
  | 2 => .superCall
  | _ => .omitted

def encodeDiagnostic (diagnostic : DelegationDiagnostic) : UInt8 :=
  match diagnostic with
  | .none => 0
  | .missingSuperclass => 1
  | .delegationCycle => 2

@[export kswiftk_lean_constructor_delegation_compute]
def compute (context : USize) (count : UInt64) (hasPrimarySyntax hasSuperclass : UInt8) : IO UInt64 := do
  let kinds := (List.range count.toNat).map fun index => decodeKind (readKind context (UInt64.ofNat index))
  let plan := diagnosticPlan (hasPrimarySyntax != 0) (hasSuperclass != 0) kinds
  for diagnostic in plan do
    writeDiagnostic context (encodeDiagnostic diagnostic)
  return UInt64.ofNat plan.length

end ParserProofs.Runtime.ConstructorDelegationFFI
