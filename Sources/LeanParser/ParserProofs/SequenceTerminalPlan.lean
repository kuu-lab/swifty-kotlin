set_option warningAsError true

namespace ParserProofs.SequenceTerminalPlan

inductive Terminal where
  | first
  | firstOrNull
  | last
  | lastOrNull
  | single
  | singleOrNull
  | count
  deriving DecidableEq, Repr

inductive ReceiverRepresentation where
  | notSequence
  | runtimeBox
  | sourceObject
  | unknown
  deriving DecidableEq, Repr

inductive Action where
  | unmatched
  | preserveSourceCall
  | keepSourceImplementation
  | rewriteRuntimeCall
  deriving DecidableEq, Repr

structure Input where
  names : List UInt8
  hasResolvedSymbol : Bool
  isFunctionSymbol : Bool
  sourceBackedSymbol : Bool
  hasReceiver : Bool
  receiver : ReceiverRepresentation
  argumentCount : Nat
  deriving DecidableEq, Repr

structure Decision where
  action : Action
  terminal : Option Terminal
  deriving DecidableEq, Repr

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def splitNames : List UInt8 → Option (List UInt8 × List UInt8)
  | [] => none
  | 0 :: rest => some ([], rest)
  | byte :: rest =>
    match splitNames rest with
    | some (head, tail) => some (byte :: head, tail)
    | none => none

def terminalBySimpleName (name : List UInt8) : Option Terminal :=
  if name == asciiBytes "first" then some .first
  else if name == asciiBytes "firstOrNull" then some .firstOrNull
  else if name == asciiBytes "last" then some .last
  else if name == asciiBytes "lastOrNull" then some .lastOrNull
  else if name == asciiBytes "single" then some .single
  else if name == asciiBytes "singleOrNull" then some .singleOrNull
  else if name == asciiBytes "count" then some .count
  else none

def terminalByFQName (name : List UInt8) : Option Terminal :=
  if name == asciiBytes "kotlin.sequences.first" || name == asciiBytes "kotlin.collections.first" then some .first
  else if name == asciiBytes "kotlin.sequences.firstOrNull" || name == asciiBytes "kotlin.collections.firstOrNull" then some .firstOrNull
  else if name == asciiBytes "kotlin.sequences.last" || name == asciiBytes "kotlin.collections.last" then some .last
  else if name == asciiBytes "kotlin.sequences.lastOrNull" || name == asciiBytes "kotlin.collections.lastOrNull" then some .lastOrNull
  else if name == asciiBytes "kotlin.sequences.single" || name == asciiBytes "kotlin.collections.single" then some .single
  else if name == asciiBytes "kotlin.sequences.singleOrNull" || name == asciiBytes "kotlin.collections.singleOrNull" then some .singleOrNull
  else if name == asciiBytes "kotlin.sequences.count" || name == asciiBytes "kotlin.collections.count" then some .count
  else none

def terminalForInput (input : Input) : Option Terminal :=
  match splitNames input.names with
  | none => none
  | some (calleeName, declarationFQName) =>
    if input.hasResolvedSymbol then
      if input.isFunctionSymbol then terminalByFQName declarationFQName else none
    else
      terminalBySimpleName calleeName

def decide (input : Input) : Decision :=
  if input.sourceBackedSymbol && input.hasReceiver && input.receiver != .runtimeBox then
    ⟨.preserveSourceCall, none⟩
  else
    match terminalForInput input with
    | none => ⟨.unmatched, none⟩
    | some terminal =>
      if input.argumentCount == 1 && input.receiver == .runtimeBox then
        ⟨.rewriteRuntimeCall, some terminal⟩
      else
        ⟨.keepSourceImplementation, some terminal⟩

def encodeAction : Action → UInt64
  | .unmatched => 0
  | .preserveSourceCall => 1
  | .keepSourceImplementation => 2
  | .rewriteRuntimeCall => 3

def encodeTerminal : Option Terminal → UInt64
  | none => 0
  | some .first => 1
  | some .firstOrNull => 2
  | some .last => 3
  | some .lastOrNull => 4
  | some .single => 5
  | some .singleOrNull => 6
  | some .count => 7

def encodeDecision (input : Input) : Array UInt64 :=
  let result := decide input
  #[encodeAction result.action, encodeTerminal result.terminal]

theorem source_backed_non_box_receiver_keeps_source_call (input : Input)
    (sourceBacked : input.sourceBackedSymbol = true)
    (hasReceiver : input.hasReceiver = true)
    (notRuntimeBox : input.receiver ≠ .runtimeBox) :
    (decide input).action = .preserveSourceCall := by
  simp [decide, sourceBacked, hasReceiver, notRuntimeBox]

end ParserProofs.SequenceTerminalPlan
