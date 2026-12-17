import ParserProofs.ConstMemberToProperty

namespace ParserProofs.Runtime.ConstMemberFold

open ParserProofs.ConstMemberFold

structure Input where
  operation : Operation
  receiver : ValueType
  arity : UInt8
  argument : ValueType
  exactArgument : Bool
  spread : Bool
  calleePath : SymbolPath
  sourceBacked : Bool
  synthetic : Bool
  syntheticStub : Bool
  function : Bool
  comparableOwner : Bool
  extensionReceiver : Bool
  declaredReceiver : ValueType
  parameters : ParameterList
  resultType : ValueType
  propertyPath : SymbolPath
  sourceBackedProperty : Bool
  propertyReceiver : ValueType

structure Result where
  allowed : Bool

-- @describe scalar
def run (input : Input) : Result :=
  let facts : CallFacts := {
    operation := input.operation
    receiver := input.receiver
    arity := input.arity.toNat
    argument := input.argument
    exactArgument := input.exactArgument
    spread := input.spread
    calleePath := input.calleePath
    sourceBacked := input.sourceBacked
    synthetic := input.synthetic
    syntheticStub := input.syntheticStub
    function := input.function
    comparableOwner := input.comparableOwner
    extensionReceiver := input.extensionReceiver
    declaredReceiver := input.declaredReceiver
    parameters := input.parameters
    resultType := input.resultType
    propertyPath := input.propertyPath
    sourceBackedProperty := input.sourceBackedProperty
    propertyReceiver := input.propertyReceiver
  }
  ⟨canFold facts⟩

end ParserProofs.Runtime.ConstMemberFold
