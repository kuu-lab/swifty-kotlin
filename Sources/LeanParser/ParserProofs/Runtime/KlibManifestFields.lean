import ParserProofs.LinkageAndOverridePlans

namespace ParserProofs.Runtime.KlibManifestFields

open ParserProofs.KlibCompatibility

structure Input where
  characters : Array UInt64
  signatureLength : UInt64
  hasSignatures : Bool

structure Result where
  signatureCount : UInt64
  values : Array UInt64

private def negativeBits (digits : List Nat) : Option UInt64 := do
  guard (!digits.isEmpty)
  let mut magnitude := 0
  for d in digits do
    guard (isAsciiDigit d)
    magnitude := magnitude * 10 + (d - asciiZero)
    guard (magnitude <= decimalOverflow)
  return 0 - magnitude.toUInt64

-- Manifest fields accept Swift signed Int spellings; compatibility checks stay stricter.
def signatureBits : List Nat → Option UInt64
  | 45 :: digits => negativeBits digits
  | 43 :: digits => (parseDecimal digits).map Nat.toUInt64
  | digits => (parseDecimal digits).map Nat.toUInt64

theorem plusUsesUnsignedMagnitude (digits : List Nat) :
    signatureBits (43 :: digits) = (parseDecimal digits).map Nat.toUInt64 := by
  rfl

-- Signed bit patterns precede half-open dependency ranges in Character units.
-- @describe word
def run (input : Input) : Result := Id.run do
  let boundary := input.signatureLength.toNat
  let units := (input.characters.extract 0 boundary).toList.map UInt64.toNat
  let signatures := if input.hasSignatures then
      (splitSignatureTokens units).filterMap signatureBits
    else [1]
  let mut values := signatures.toArray
  let mut start := boundary
  for i in [boundary:input.characters.size] do
    if isSignatureSeparator input.characters[i]!.toNat then
      if start < i then
        values := (values.push (start - boundary).toUInt64).push (i - boundary).toUInt64
      start := i + 1
  if start < input.characters.size then
    values := (values.push (start - boundary).toUInt64).push (input.characters.size - boundary).toUInt64
  return ⟨signatures.length.toUInt64, values⟩

end ParserProofs.Runtime.KlibManifestFields
