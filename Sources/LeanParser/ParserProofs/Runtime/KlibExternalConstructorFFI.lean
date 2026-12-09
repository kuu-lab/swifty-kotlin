import ParserProofs.KlibExternalConstructor

namespace ParserProofs.Runtime.KlibExternalConstructorFFI

open ParserProofs.KlibExternalConstructor

@[extern "kswiftk_lean_klib_external_constructor_read_arity"]
opaque readArity (context : USize) (candidate : UInt64) : UInt64

@[extern "kswiftk_lean_klib_external_constructor_read_compatibility"]
opaque readCompatibility (context : USize) (candidate argument : UInt64) : UInt8

@[export kswiftk_lean_klib_external_constructor_argument_storage]
def storage (hasCurrent hasPre240 : UInt8) : UInt8 :=
  match argumentStorage (hasCurrent != 0) (hasPre240 != 0) with
  | .current => 0
  | .pre240 => 1
  | .regular => 2

@[export kswiftk_lean_klib_external_constructor_select]
def select (context : USize) (argumentCount candidateCount : UInt64) : UInt64 :=
  let result := selectUnique candidateCount.toNat fun candidate =>
    let arity := readArity context candidate.toUInt64
    let parameterCount := if arity == 0xFFFFFFFFFFFFFFFF then none else some arity.toNat
    applicable argumentCount.toNat parameterCount fun argument =>
      match readCompatibility context candidate.toUInt64 argument.toUInt64 with
      | 0 => .unknown
      | 1 => .subtype
      | _ => .mismatch
  match result with
  | none => 0
  | some index => (index + 1).toUInt64

end ParserProofs.Runtime.KlibExternalConstructorFFI
