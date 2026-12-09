import ParserProofs.CallableInvocationScope

namespace ParserProofs.Runtime.CallableInvocationScopeFFI

open ParserProofs.CallableInvocationScope

@[extern "kswiftk_lean_callable_invocation_scope_query"]
opaque query (context : USize) (kind : UInt8) (index : USize) : USize

@[export kswiftk_lean_callable_invocation_scope_compute]
def compute (context : USize) (isLocal : UInt8) : UInt8 :=
  priority (isLocal != 0) {
    hasNominalOwner := fun _ => query context 0 0 != 0
    isMemberExtension := fun _ => query context 1 0 != 0
    importCount := fun _ =>
      match (query context 2 0).toNat with
      | 0 => none
      | count + 1 => some count
    namedImport := fun index =>
      match (query context 3 (USize.ofNat index)).toNat with
      | 1 => .unaliased
      | 2 => .matchingAlias
      | 3 => .differentAlias
      | _ => .unrelated
    isSamePackage := fun _ => query context 4 0 != 0
    hasWildcardImport := fun _ => query context 5 0 != 0
  }

end ParserProofs.Runtime.CallableInvocationScopeFFI
