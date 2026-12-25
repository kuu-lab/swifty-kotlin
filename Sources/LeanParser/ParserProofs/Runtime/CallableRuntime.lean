import ParserProofs.Callable

set_option warningAsError true

namespace ParserProofs.Runtime.CallableConflictFFI

open ParserProofs.CallableConflict

def decodeDeclaration (flags : UInt8) : Declaration where
  isExpect := flags &&& 1 != 0
  isActual := flags &&& 2 != 0
  isSynthetic := flags &&& 4 != 0
  isPrivate := flags &&& 8 != 0
  isTopLevel := flags &&& 16 != 0
  isImported := flags &&& 32 != 0
  isBundledStdlib := flags &&& 64 != 0

@[export kswiftk_lean_callable_conflict_comparison]
def compare (incoming existing context : UInt8) : UInt8 :=
  match comparison (decodeDeclaration incoming) (decodeDeclaration existing)
      (context &&& 1 != 0) (context &&& 2 != 0) (context &&& 4 != 0) with
  | .skip => 0
  | .source => 1
  | .jvmErased => 2

structure Input where
  incoming : UInt8
  existing : UInt8
  context : UInt8

structure Result where
  comparison : UInt8

-- @describe scalar ParserProofs.Runtime.CallableConflictFFI.run
def run (input : Input) : Result :=
  ⟨compare input.incoming input.existing input.context⟩

end ParserProofs.Runtime.CallableConflictFFI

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

/-
Record-shaped callable invoke ABI decision for the generated scalar binding.
-/


namespace ParserProofs.Runtime.CallableInvokeABI

structure InvokeInput where
  contextReceiverCount : UInt64
  valueParameterCount : UInt64
  hasExtensionReceiver : UInt8
  isSuspend : UInt8

structure InvokeResult where
  family : UInt8
  arity : UInt8

private def encodeSelection : ParserProofs.CallableInvokeABI.InvokeSelection → InvokeResult
  | .fallback => ⟨0, 0⟩
  | .regular arity => ⟨1, UInt8.ofNat arity⟩
  | .suspend arity => ⟨2, UInt8.ofNat arity⟩

-- @describe scalar ParserProofs.Runtime.CallableInvokeABI.run
def run (input : InvokeInput) : InvokeResult :=
  encodeSelection (ParserProofs.CallableInvokeABI.selectInvokeABI {
    contextReceiverCount := input.contextReceiverCount.toNat
    valueParameterCount := input.valueParameterCount.toNat
    hasExtensionReceiver := input.hasExtensionReceiver != 0
    isSuspend := input.isSuspend != 0
  })

end ParserProofs.Runtime.CallableInvokeABI

namespace ParserProofs.Runtime.CallableReferenceTargetFFI

open ParserProofs.CallableReferenceTarget

@[extern "kswiftk_lean_callable_reference_read_candidate"]
private opaque readCandidate (context index : USize) : UInt32

@[extern "kswiftk_lean_callable_reference_expected_context"]
private opaque expectedContextCode (context : USize) : IO UInt8

@[extern "kswiftk_lean_callable_reference_probe_binding"]
private opaque bindingCode (context : USize) (probe : UInt8) (candidate : UInt32) : IO UInt8

@[extern "kswiftk_lean_callable_reference_allows_unmatched"]
private opaque allowsUnmatched (context : USize) (candidate : UInt32) : IO Bool

private def expectedContext (context : USize) : IO ExpectedContext := do
  return match ← expectedContextCode context with
  | 0 => .unconstrained
  | 1 => .returnOnly
  | 2 => .function false
  | 3 => .function true
  | _ => .invalid

private def bindingFor (context : USize) (probe : Probe) (candidate : Nat) : IO (Option Binding) := do
  let probeCode : UInt8 := match probe with
    | .returnOnly => 0
    | .exactFunction => 1
    | .relaxedReturn => 2
  return match ← bindingCode context probeCode (UInt32.ofNat candidate) with
  | 1 => some ⟨false, false⟩
  | 2 => some ⟨false, true⟩
  | 3 => some ⟨true, false⟩
  | 4 => some ⟨true, true⟩
  | _ => none

@[export kswiftk_lean_callable_reference_target_compute]
def compute (context count : USize) : IO UInt64 := do
  let candidates := (List.range count.toNat).map fun index =>
    (readCandidate context (USize.ofNat index)).toNat
  let selected ← choose candidates (expectedContext context) (bindingFor context)
    (fun candidate => allowsUnmatched context (UInt32.ofNat candidate))
  return UInt64.ofNat (selected.map (· + 1) |>.getD 0)

end ParserProofs.Runtime.CallableReferenceTargetFFI
