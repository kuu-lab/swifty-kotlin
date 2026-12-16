import ParserProofs.ConstMemberToProperty

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe scalar ParserProofs.Runtime.ConstMemberFold.run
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
end

section
namespace ParserProofs.Runtime.ConstPropertyHeader

open ParserProofs.ConstPropertyValidation

structure Input where
  isVar : Bool
  hasGetter : Bool
  hasInitializer : Bool
  annotation : AnnotationKind
  isNonNull : Bool

structure Result where
  mutableProperty : Bool
  customGetter : Bool
  missingInitializer : Bool
  invalidType : Bool

-- @describe scalar ParserProofs.Runtime.ConstPropertyHeader.run
def run (input : Input) : Result :=
  let diagnostics := headerDiagnostics input.isVar input.hasGetter
    input.hasInitializer input.annotation input.isNonNull
  ⟨diagnostics.mutableProperty, diagnostics.customGetter,
    diagnostics.missingInitializer, diagnostics.invalidType⟩

end ParserProofs.Runtime.ConstPropertyHeader
end

section
namespace ParserProofs.Runtime.ConstPropertyPosition

open ParserProofs.ConstPropertyValidation

structure Input where
  site : OwnerSite
  isVar : Bool

structure Result where
  invalidPosition : Bool
  mutableProperty : Bool

-- @describe scalar ParserProofs.Runtime.ConstPropertyPosition.run
def run (input : Input) : Result :=
  ⟨invalidPosition input.site, input.isVar⟩

end ParserProofs.Runtime.ConstPropertyPosition
end
