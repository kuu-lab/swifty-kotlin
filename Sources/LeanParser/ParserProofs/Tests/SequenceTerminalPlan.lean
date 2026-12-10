import ParserProofs.SequenceTerminalPlan

namespace ParserProofs.SequenceTerminalPlan.Tests

open ParserProofs.SequenceTerminalPlan

def input (name : String) (receiver : ReceiverRepresentation) (argumentCount : Nat) : Input :=
  { names := asciiBytes name ++ [0]
    hasResolvedSymbol := false
    isFunctionSymbol := false
    sourceBackedSymbol := false
    hasReceiver := true
    receiver := receiver
    argumentCount := argumentCount }

example : (decide (input "first" .runtimeBox 1)).terminal = some .first := by rfl
example : (decide (input "firstOrNull" .runtimeBox 1)).terminal = some .firstOrNull := by rfl
example : (decide (input "last" .runtimeBox 1)).terminal = some .last := by rfl
example : (decide (input "lastOrNull" .runtimeBox 1)).terminal = some .lastOrNull := by rfl
example : (decide (input "single" .runtimeBox 1)).terminal = some .single := by rfl
example : (decide (input "singleOrNull" .runtimeBox 1)).terminal = some .singleOrNull := by rfl
example : (decide (input "count" .runtimeBox 1)).terminal = some .count := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "kotlin.sequences.first"
      hasResolvedSymbol := true
      isFunctionSymbol := true } = some .first := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "other.package.first"
      hasResolvedSymbol := true
      isFunctionSymbol := true } = none := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "kotlin.sequences.first"
      hasResolvedSymbol := true
      isFunctionSymbol := false } = none := by rfl

example :
    (decide { (input "single" .runtimeBox 1) with argumentCount := 2 }) =
      ⟨.keepSourceImplementation, some .single⟩ := by rfl

example :
    (decide { (input "singleOrNull" .runtimeBox 1) with argumentCount := 2 }) =
      ⟨.keepSourceImplementation, some .singleOrNull⟩ := by rfl

example :
    (decide { (input "first" .sourceObject 1) with sourceBackedSymbol := true }) =
      ⟨.preserveSourceCall, none⟩ := by rfl

example :
    (decide { (input "last" .unknown 1) with sourceBackedSymbol := true }) =
      ⟨.preserveSourceCall, none⟩ := by rfl

end ParserProofs.SequenceTerminalPlan.Tests
