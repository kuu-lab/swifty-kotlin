set_option warningAsError true

namespace ParserProofs.InlineLambdaResolution

structure Producer where
  calleeNameBytes : List UInt8
  argumentSymbol : Option Nat
  captureArgument : Option Nat
deriving Repr, DecidableEq

structure Resolution where
  symbol : Nat
  captureArgument : Option Nat
deriving Repr, DecidableEq

def bytesStartWith : List UInt8 → List UInt8 → Bool
  | _, [] => true
  | [], _ :: _ => false
  | actual :: rest, expected :: expectedRest => actual == expected && bytesStartWith rest expectedRest

def isFactoryName (name : List UInt8) : Bool :=
  bytesStartWith name "kk_function_create".toUTF8.data.toList
    || name == "kk_suspend_function_create".toUTF8.data.toList

def resolveProducer (functionSymbols : List Nat) (producer : Producer) : Option Resolution :=
  match producer.argumentSymbol with
  | some symbol =>
    if isFactoryName producer.calleeNameBytes then
      if symbol ∈ functionSymbols then some ⟨symbol, producer.captureArgument⟩ else none
    else none
  | none => none

def firstProducerResolution (functionSymbols : List Nat) : List Producer → Option Resolution
  | [] => none
  | producer :: rest =>
    match resolveProducer functionSymbols producer with
    | some resolution => some resolution
    | none => firstProducerResolution functionSymbols rest

def resolve (producerCount : Nat) (directSymbol : Option Nat)
    (functionSymbols : List Nat) (producers : List Producer) : Option Resolution :=
  if producerCount > 1 then none
  else
    match directSymbol with
    | some symbol =>
      if symbol ∈ functionSymbols then some ⟨symbol, none⟩
      else firstProducerResolution functionSymbols producers
    | none => firstProducerResolution functionSymbols producers

theorem multiple_producers_stay_dynamic (directSymbol : Option Nat)
    (functionSymbols : List Nat) (producers : List Producer) :
    resolve 2 directSymbol functionSymbols producers = none := by
  rfl

theorem direct_symbol_precedes_producers (symbol : Nat) (functionSymbols : List Nat)
    (producers : List Producer) (available : symbol ∈ functionSymbols) :
    resolve 1 (some symbol) functionSymbols producers = some ⟨symbol, none⟩ := by
  simp [resolve, available]

theorem first_matching_producer_wins (functionSymbols : List Nat) (producer : Producer)
    (rest : List Producer) (resolution : Resolution)
    (matched : resolveProducer functionSymbols producer = some resolution) :
    firstProducerResolution functionSymbols (producer :: rest) = some resolution := by
  simp [firstProducerResolution, matched]

end ParserProofs.InlineLambdaResolution
