import ParserProofs.KlibCallableSignature

namespace ParserProofs.Runtime.KlibCallableSignatureFFI

open ParserProofs.KlibCallableSignature

private def absent : UInt64 := 0xffffffffffffffff
private def ownerSelf : UInt64 := 0xfffffffffffffffe

@[extern "kswiftk_lean_klib_callable_input"]
opaque readInput (context offset : USize) : UInt64

@[extern "kswiftk_lean_klib_callable_resolve"]
opaque resolveType (context : USize) (index : UInt64) : IO (Option String)

private def optionalIndex (index : UInt64) : Option UInt64 :=
  if index == absent then none else some index

@[export kswiftk_lean_klib_callable_compute]
def compute (context : USize) (flags : UInt8) (contextCount valueCount : USize) : IO (Option String) := do
  let read := fun offset => readInput context (USize.ofNat offset)
  let callable : Callable UInt64 := {
    isConstructor := flags &&& 1 != 0
    hasDispatchReceiver := flags &&& 2 != 0
    isSuspend := flags &&& 4 != 0
    extensionReceiver := optionalIndex (read 0)
    declaredReturn := read 1
    contextParameters := (List.range contextCount.toNat).toArray.map (fun index => read (2 + index))
    valueParameters := (List.range valueCount.toNat).toArray.map fun index =>
      let offset := 2 + contextCount.toNat + 2 * index
      (read offset, optionalIndex (read (offset + 1)))
  }
  materialize callable fun source =>
    resolveType context (match source with
      | .indexed index => index
      | .ownerSelf => ownerSelf)

end ParserProofs.Runtime.KlibCallableSignatureFFI
