import ParserProofs.RuntimeFactorySignature

namespace ParserProofs.Runtime.RuntimeFactorySignature

open ParserProofs.RuntimeFactorySignature

-- Logical function flags followed by physical parameters as [kind, UTF-8 length, bytes...].
structure ScanInput where
  words : Array UInt64
  logicalCount : UInt64

structure ScanResult where
  valid : Bool
  isMatch : Bool

private def decodeKind (kind : UInt64) : Option AbiKind :=
  match kind with
  | 0 => some .other
  | 1 => some .intptr
  | 2 => some .nullableConstUInt8Pointer
  | _ => none

private def decodeAbi (words : List UInt64) : Nat → Option (List AbiParameter)
  | 0 => if words.isEmpty then some [] else none
  | fuel + 1 => match words with
    | [] => some []
    | kind :: length :: bytes => do
      let kind ← decodeKind kind
      let (name, rest) := bytes.splitAt length.toNat
      if name.length != length.toNat || name.any (· > 255) then none else
        let name ← String.fromUTF8? ⟨(name.map UInt64.toUInt8).toArray⟩
        let parameters ← decodeAbi rest fuel
        pure (⟨kind, name⟩ :: parameters)
    | _ => none

-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let (logical, physical) := input.words.toList.splitAt input.logicalCount.toNat
  if logical.length != input.logicalCount.toNat || logical.any (· > 1) then
    return ⟨false, false⟩
  let some abi := decodeAbi physical (physical.length / 2)
    | return ⟨false, false⟩
  return ⟨true, matchesSignature (logical.map (· == 1)) abi⟩

end ParserProofs.Runtime.RuntimeFactorySignature
