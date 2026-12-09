import ParserProofs.JVMEnumEntryInitialization

namespace ParserProofs.Runtime.JVMEnumEntryInitialization

private def absent : UInt64 := 0xffffffffffffffff

private def optionalID (wire : UInt64) : Option UInt64 :=
  if wire == absent then none else some wire

@[export kswiftk_lean_jvm_enum_entry_plan]
def entryPlan (owner name bodyOwner bodyName bound primary : UInt64) (declared : Array UInt64) : UInt64 :=
  match ParserProofs.JVMEnumEntryInitialization.plan owner name (optionalID bodyOwner)
      (optionalID bodyName) (optionalID bound) (optionalID primary) declared with
  | none => absent
  | some result => (result.constructor <<< 1) ||| (if result.usesEntryClass then 1 else 0)

@[export kswiftk_lean_jvm_enum_entry_needs_default_arguments]
def needsDefaultArguments (masks : Array UInt32) : Bool :=
  ParserProofs.JVMEnumEntryInitialization.needsDefaultArguments masks

end ParserProofs.Runtime.JVMEnumEntryInitialization
