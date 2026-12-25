import ParserProofs.JVMGenericSignaturePlans

set_option warningAsError true

section

/- Original module: JVMValueGenericSignature. -/

namespace ParserProofs.Runtime.JVMValueGenericSignature

open ParserProofs.JVMValueGenericSignature

structure ScanInput where
  values : Array UInt64
  outputLimit : UInt64

structure ScanResult where
  valid : Bool
  count : Nat
  output : Array UInt64

private abbrev Decoder (α : Type) := List UInt64 → Option (α × List UInt64)

private def string : Decoder Bytes := fun words => do
  let length :: rest := words | none
  let (bytes, remaining) := rest.splitAt length.toNat
  if bytes.length != length.toNat || bytes.any (· > 255) then none
  else some (bytes.map UInt64.toUInt8, remaining)

private def readItems (item : Decoder α) : Nat → Decoder (List α)
  | 0 => fun words => some ([], words)
  | n + 1 => fun words => do
    let (value, rest) ← item words
    let (values, remaining) ← readItems item n rest
    return (value :: values, remaining)

private def list (item : Decoder α) : Decoder (List α) := fun words => do
  let count :: rest := words | none
  readItems item count.toNat rest

private def carrier : Decoder (Option Carrier) := fun words => do
  match words with
  | 0 :: rest => return (none, rest)
  | 1 :: rest =>
    let (underlying, rest) ← string rest
    let (input, rest) ← string rest
    let (parameters, rest) ← list string rest
    return (some ⟨underlying, input, parameters⟩, rest)
  | _ => none

private def logicalType : Decoder LogicalType := fun words => do
  let (descriptor, rest) ← string words
  let (info, rest) ← carrier rest
  return (⟨descriptor, info⟩, rest)

private def decodeAndAdapt (words : List UInt64) : Option Bytes := do
  let receiverOffset :: rest := words | none
  let (signature, rest) ← string rest
  let (logicalParameters, rest) ← list logicalType rest
  let (logicalResult, rest) ← logicalType rest
  let (physicalParameters, rest) ← list string rest
  let (physicalResult, rest) ← string rest
  let (owner, []) ← carrier rest | none
  adapt signature logicalParameters logicalResult physicalParameters physicalResult receiverOffset.toNat owner

-- @describe word ParserProofs.Runtime.JVMValueGenericSignature.run
def run (input : ScanInput) : ScanResult :=
  match decodeAndAdapt input.values.toList with
  | none => ⟨false, 0, #[]⟩
  | some bytes =>
    let count := bytes.length
    ⟨true, count, if count <= input.outputLimit.toNat then (bytes.map UInt8.toUInt64).toArray else #[]⟩

end ParserProofs.Runtime.JVMValueGenericSignature

end

section

/- Original module: SignatureVariance. -/

namespace ParserProofs.Runtime.SignatureVariance

structure SignatureVarianceInput where
  kind : ParserProofs.ArgKind
  declVariance : ParserProofs.Variance
  parameterPosition : Bool
  suppressed : Bool
  argumentFinal : Bool
  forcedWildcard : Bool

structure SignatureVarianceResult where
  sigPrefix : ParserProofs.SigPrefix

-- @describe scalar ParserProofs.Runtime.SignatureVariance.run
def run (input : SignatureVarianceInput) : SignatureVarianceResult :=
  ⟨ParserProofs.variancePrefix
    input.kind
    input.declVariance
    input.parameterPosition
    input.suppressed
    input.argumentFinal
    input.forcedWildcard⟩

end ParserProofs.Runtime.SignatureVariance

end
