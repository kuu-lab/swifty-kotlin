import ParserProofs.LambdaConversionPlans

namespace ParserProofs.Runtime.InlineLambdaCapturePlan

open ParserProofs

-- @describe word ParserProofs.Runtime.InlineLambdaCapturePlan.run
def run (input : InlineLambdaCapturePlanInput) : InlineLambdaCapturePlanResult :=
  inlineLambdaCapturePlan input

end ParserProofs.Runtime.InlineLambdaCapturePlan

namespace ParserProofs.Runtime.InlineLambdaResolution

structure Input where
  words : Array UInt64
  producerCount : UInt64
  hasDirectSymbol : Bool
  directSymbol : UInt64

structure Result where
  valid : Bool
  hasSymbol : Bool
  symbol : UInt64
  hasCapture : Bool
  capture : UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def decodeProducers (words : Array UInt64) : Option (List ParserProofs.InlineLambdaResolution.Producer) := Id.run do
  if words.isEmpty then return none
  let count := (wordAt words 0).toNat
  if count > words.size then return none
  let mut producers : Array ParserProofs.InlineLambdaResolution.Producer := #[]
  let mut cursor := 1
  for _ in [0:count] do
    if cursor >= words.size then return none
    let nameCount := (wordAt words cursor).toNat
    let flagsStart := cursor + 1 + nameCount
    if flagsStart + 4 > words.size then return none
    let bytesValid := (List.range nameCount).all fun offset =>
      (wordAt words (cursor + 1 + offset)).toNat < 256
    if !bytesValid then return none
    let name := (List.range nameCount).map fun offset =>
      (wordAt words (cursor + 1 + offset)).toUInt8
    let hasArgument := wordAt words flagsStart != 0
    let argumentSymbol := wordAt words (flagsStart + 1)
    let hasCapture := wordAt words (flagsStart + 2) != 0
    let captureArgument := wordAt words (flagsStart + 3)
    producers := producers.push {
      calleeNameBytes := name
      argumentSymbol := if hasArgument then some argumentSymbol.toNat else none
      captureArgument := if hasCapture then some captureArgument.toNat else none
    }
    cursor := flagsStart + 4
  if cursor != words.size then return none
  return some producers.toList

-- @describe word ParserProofs.Runtime.InlineLambdaResolution.run
def run (input : Input) : Result := Id.run do
  if input.words.isEmpty then return ⟨false, false, 0, false, 0⟩
  let functionCount := (wordAt input.words 0).toNat
  if functionCount + 1 > input.words.size then return ⟨false, false, 0, false, 0⟩
  let functionSymbols := (List.range functionCount).map fun index =>
    (wordAt input.words (index + 1)).toNat
  let producerRecords := input.words.extract (functionCount + 1) input.words.size
  let some producers := decodeProducers producerRecords | return ⟨false, false, 0, false, 0⟩
  let directSymbol := if input.hasDirectSymbol then some input.directSymbol.toNat else none
  match ParserProofs.InlineLambdaResolution.resolve input.producerCount.toNat directSymbol functionSymbols producers with
  | none => return ⟨true, false, 0, false, 0⟩
  | some resolution =>
    match resolution.captureArgument with
    | none => return ⟨true, true, UInt64.ofNat resolution.symbol, false, 0⟩
    | some capture => return ⟨true, true, UInt64.ofNat resolution.symbol, true, UInt64.ofNat capture⟩

end ParserProofs.Runtime.InlineLambdaResolution
