import ParserProofs.ResolvedSupertypeDiagnostics

namespace ParserProofs.Runtime.ResolvedSupertypeDiagnostics

open ParserProofs.ResolvedSupertypeDiagnostics

structure ScanInput where
  bytes : ByteArray
  declarationKind : UInt64
  candidateCount : UInt64

structure ScanResult where
  valid : Bool
  diagnosticCount : UInt64
  words : Array UInt64

private def byteAtFast (bytes : ByteArray) (index : Nat) : Nat :=
  (bytes.data.getD index 0).toNat

private def wordAtFast (bytes : ByteArray) (index : Nat) : Nat := Id.run do
  let mut value := 0
  for byteIndex in [0:8] do
    value := value + byteAtFast bytes (index + byteIndex) * 256 ^ byteIndex
  return value

private def scanFast (bytes : ByteArray) (declaration count : Nat) : Option (Array UInt64) := Id.run do
  if declaration > interfaceDeclaration || bytes.size != count * rowWidth then
    return none
  let mut words := Array.mkEmpty (count * 4)
  for row in [0:count] do
    let base := row * rowWidth
    let supertype := byteAtFast bytes base
    let rangeStart := wordAtFast bytes (base + 1)
    let rangeEnd := wordAtFast bytes (base + 9)
    if supertype > otherSupertype || rangeStart > rangeEnd then
      return none
    let diagnostic := diagnosticFor declaration supertype
    if diagnostic != noDiagnostic then
      words := words.push (UInt64.ofNat row)
      words := words.push (UInt64.ofNat diagnostic)
      words := words.push (UInt64.ofNat rangeStart)
      words := words.push (UInt64.ofNat rangeEnd)
  return some words

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match scanFast input.bytes input.declarationKind.toNat input.candidateCount.toNat with
  | none => ⟨false, 0, #[]⟩
  | some words => ⟨true, UInt64.ofNat (words.size / 4), words⟩

end ParserProofs.Runtime.ResolvedSupertypeDiagnostics
