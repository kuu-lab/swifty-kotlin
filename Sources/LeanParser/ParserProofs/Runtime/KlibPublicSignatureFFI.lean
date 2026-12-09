import ParserProofs.KlibPublicSignature

namespace ParserProofs.Runtime.KlibPublicSignatureFFI

open ParserProofs.KlibPublicSignature

@[extern "kswiftk_lean_klib_public_signature_read"]
opaque readNode (context : USize) (frame index : UInt64) : IO (UInt8 × UInt64 × UInt64)

@[extern "kswiftk_lean_klib_public_signature_assemble"]
opaque assembleNode (context : USize) (frame : UInt64) : IO Bool

private def read (context : USize) (frame : Nat) (index : UInt64) :
    ExceptT Failure IO Signature := do
  match ← readNode context (UInt64.ofNat frame) index with
  | (0, _, _) => return .common
  | (1, property, _) => return .accessor property
  | (2, container, inner) => return .composite container inner
  | (3, _, _) => return .fileLocal
  | (4, _, _) => return .scopedLocal
  | (5, _, _) => return .local
  | (6, _, _) => return .file
  | _ => throw .decoding

private def assemble (context : USize) (frame : Nat) : ExceptT Failure IO Unit := do
  unless ← assembleNode context (UInt64.ofNat frame) do throw .decoding

@[export kswiftk_lean_klib_public_signature_resolve]
def run (context : USize) (index : UInt64) : IO UInt64 := do
  match ← (resolve (read context) (assemble context) 64 index).run with
  | .ok false => return 0
  | .ok true => return 1
  | .error .depthLimit => return 2
  | .error .decoding => return 3

end ParserProofs.Runtime.KlibPublicSignatureFFI
