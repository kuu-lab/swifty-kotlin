import ParserProofs.CallableReflectionParameterPlan

namespace ParserProofs.Runtime.CallableReflectionParameters

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def decodeBool (word : UInt64) : Bool := word != 0

private def boolFlags (values : Array UInt64) (start count : Nat) : Array Bool :=
  (List.range count).toArray.map fun index => decodeBool (inputAt values (start + index))

private def encodeNameSource : ParserProofs.CallableReflectionParameterPlan.NameSource → UInt64
  | .none => 0
  | .context => 1
  | .value => 2
  | .setter => 3

private def encodeOptionalNat : Option Nat → UInt64
  | none => 0
  | some index => UInt64.ofNat (index + 1)

-- @describe word
def run (input : Input) : Result := Id.run do
  let values := input.values
  if values.size < 11 then return ⟨0, #[]⟩
  let parameterCount := (inputAt values 0).toNat
  let receiverCount := (inputAt values 1).toNat
  let contextParameterCount := (inputAt values 2).toNat
  let contextParameterSymbolCount := (inputAt values 3).toNat
  let valueParameterSymbolCount := (inputAt values 4).toNat
  let optionalCount := (inputAt values 10).toNat
  let varargCountIndex := 11 + optionalCount
  if varargCountIndex >= values.size then return ⟨0, #[]⟩
  let varargCount := (inputAt values varargCountIndex).toNat
  if values.size != varargCountIndex + 1 + varargCount then return ⟨0, #[]⟩
  let flagsAreBoolean :=
    ((List.range optionalCount).all fun index => inputAt values (11 + index) ≤ 1) &&
    ((List.range varargCount).all fun index => inputAt values (varargCountIndex + 1 + index) ≤ 1)
  let headerBooleansAreValid := (List.range 5).all fun index => inputAt values (5 + index) ≤ 1
  if !flagsAreBoolean || !headerBooleansAreValid then return ⟨0, #[]⟩
  let planInput : ParserProofs.CallableReflectionParameterPlan.Input := {
    parameterCount,
    receiverCount,
    contextParameterCount,
    contextParameterSymbolCount,
    valueParameterSymbolCount,
    optionalFlags := boolFlags values 11 optionalCount,
    varargFlags := boolFlags values (varargCountIndex + 1) varargCount,
    isSetter := decodeBool (inputAt values 5),
    hasReceiverTargetInfo := decodeBool (inputAt values 6),
    receiverMatchesContext := decodeBool (inputAt values 7),
    isExtensionPropertyReceiver := decodeBool (inputAt values 8),
    receiverOwnerIsClassLike := decodeBool (inputAt values 9)
  }
  let rows := (ParserProofs.CallableReflectionParameterPlan.plan planInput).flatMap fun parameter =>
    #[encodeNameSource parameter.nameSource,
      encodeOptionalNat (match parameter.nameSource with
        | .context | .value => some parameter.nameIndex
        | .none | .setter => none),
      encodeOptionalNat parameter.valueParameterIndex,
      if parameter.isOptional then 1 else 0,
      if parameter.isVararg then 1 else 0,
      UInt64.ofNat parameter.kind]
  return ⟨1, rows⟩

end ParserProofs.Runtime.CallableReflectionParameters
