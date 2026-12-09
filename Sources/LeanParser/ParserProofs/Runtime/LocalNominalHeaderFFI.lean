import ParserProofs.LocalNominalHeader
import ParserProofs.Runtime.TypeArgumentScans

namespace ParserProofs.Runtime.LocalNominalHeaderFFI

open TypeArguments.FFI

def read (context : USize) (index : Nat) : LocalNominalHeader.Token :=
  let raw := readToken context index.toUSize
  let lex : LexToken := {
    kind := decodeKind raw.toUInt8
    identifierLike := raw &&& 512 != 0
    useSiteTarget := raw &&& 1024 != 0
  }
  ⟨lex, raw &&& 2048 != 0, raw &&& 4096 != 0⟩

@[export kswiftk_lean_local_nominal_header]
def scan (context count start : USize) : UInt64 :=
  match LocalNominalHeader.scan count.toNat (read context) start.toNat with
  | none => 0
  | some head => (2 * head.index + if head.hasName then 2 else 1).toUInt64

end ParserProofs.Runtime.LocalNominalHeaderFFI
