import Std.Data.HashMap

set_option warningAsError true

namespace ParserProofs.ErasedGenericReturnLambdaClaims

structure Argument where
  expression : UInt64
  isLambdaLiteral : Bool
  hasFunctionType : Bool
  functionReturnType : UInt64
  deriving Repr, DecidableEq

structure Parameter where
  returnKind : UInt64
  returnType : UInt64
  returnSymbol : UInt64
  deriving Repr, DecidableEq

structure Call where
  arguments : Array Argument
  parameters : Array Parameter
  mappings : Array (UInt64 × UInt64)
  typeParameterSymbols : Array UInt64
  substitutedTypes : Array UInt64
  deriving Repr, DecidableEq

private def parameterIndex (symbols : Array UInt64) (symbol : UInt64) : Option Nat :=
  (List.range symbols.size).find? (fun index => symbols.getD index 0 == symbol)

def substitutedReturnType (call : Call) (argument : Argument) (parameter : Parameter) : UInt64 :=
  if call.substitutedTypes.size == call.typeParameterSymbols.size then
    match parameterIndex call.typeParameterSymbols parameter.returnSymbol with
    | some index => call.substitutedTypes.getD index parameter.returnType
    | none => if argument.hasFunctionType then argument.functionReturnType else parameter.returnType
  else if argument.hasFunctionType then argument.functionReturnType else parameter.returnType

private def parameterIndexMap (symbols : Array UInt64) : Std.HashMap UInt64 Nat := Id.run do
  let mut result : Std.HashMap UInt64 Nat := {}
  for index in [0:symbols.size] do
    let symbol := symbols.getD index 0
    if !result.contains symbol then
      result := result.insert symbol index
  return result

private def substitutedReturnTypeIndexed (indices : Std.HashMap UInt64 Nat)
    (call : Call) (argument : Argument) (parameter : Parameter) : UInt64 :=
  if call.substitutedTypes.size == call.typeParameterSymbols.size then
    match indices[parameter.returnSymbol]? with
    | some index => call.substitutedTypes.getD index parameter.returnType
    | none => if argument.hasFunctionType then argument.functionReturnType else parameter.returnType
  else if argument.hasFunctionType then argument.functionReturnType else parameter.returnType

def collectCall (call : Call) : Array UInt64 := Id.run do
  let indices := parameterIndexMap call.typeParameterSymbols
  let mut claims := #[]
  for mapping in call.mappings do
    if let some argument := call.arguments[mapping.1.toNat]? then
      if let some parameter := call.parameters[mapping.2.toNat]? then
        if argument.isLambdaLiteral && parameter.returnKind == 2 then
          claims := claims.push argument.expression
          claims := claims.push parameter.returnSymbol
          claims := claims.push (substitutedReturnTypeIndexed indices call argument parameter)
  return claims

private def takeWords (words : Array UInt64) (cursor count : Nat) : Option (Array UInt64 × Nat) :=
  if cursor > words.size || count > words.size - cursor then none
  else some (words.extract cursor (cursor + count), cursor + count)

private def decodeArguments (words : Array UInt64) : Option (Array Argument) := do
  if words.size % 4 != 0 then none
  let mut arguments := #[]
  for index in [0:words.size / 4] do
    let offset := index * 4
    let lambdaFlag := words.getD (offset + 1) 2
    let functionFlag := words.getD (offset + 2) 2
    if lambdaFlag > 1 || functionFlag > 1 then none
    arguments := arguments.push {
      expression := words.getD offset 0
      isLambdaLiteral := lambdaFlag == 1
      hasFunctionType := functionFlag == 1
      functionReturnType := words.getD (offset + 3) 0
    }
  return arguments

private def decodeParameters (words : Array UInt64) : Option (Array Parameter) := do
  if words.size % 3 != 0 then none
  let mut parameters := #[]
  for index in [0:words.size / 3] do
    let offset := index * 3
    let returnKind := words.getD offset 3
    if returnKind > 2 then none
    parameters := parameters.push {
      returnKind := returnKind
      returnType := words.getD (offset + 1) 0
      returnSymbol := words.getD (offset + 2) 0
    }
  return parameters

private def decodeMappings (words : Array UInt64) : Option (Array (UInt64 × UInt64)) := do
  if words.size % 2 != 0 then none
  let mut mappings := #[]
  for index in [0:words.size / 2] do
    mappings := mappings.push (words.getD (index * 2) 0, words.getD (index * 2 + 1) 0)
  return mappings

private def parseCall (words : Array UInt64) (cursor : Nat) : Option (Call × Nat) := do
  let some argumentCount := words[cursor]?.map UInt64.toNat | none
  let some parameterCount := words[cursor + 1]?.map UInt64.toNat | none
  let some mappingCount := words[cursor + 2]?.map UInt64.toNat | none
  let some typeParameterCount := words[cursor + 3]?.map UInt64.toNat | none
  let some substitutedCount := words[cursor + 4]?.map UInt64.toNat | none
  let mut next := cursor + 5
  let (argumentWords, argumentEnd) ← takeWords words next (argumentCount * 4)
  next := argumentEnd
  let (parameterWords, parameterEnd) ← takeWords words next (parameterCount * 3)
  next := parameterEnd
  let (mappingWords, mappingEnd) ← takeWords words next (mappingCount * 2)
  next := mappingEnd
  let (typeParameterSymbols, typeParameterEnd) ← takeWords words next typeParameterCount
  next := typeParameterEnd
  let (substitutedTypes, substitutedEnd) ← takeWords words next substitutedCount
  next := substitutedEnd
  let arguments ← decodeArguments argumentWords
  let parameters ← decodeParameters parameterWords
  let mappings ← decodeMappings mappingWords
  return ({ arguments, parameters, mappings, typeParameterSymbols, substitutedTypes }, next)

private def parseCalls (words : Array UInt64) : Option (Array Call) := do
  if words.isEmpty then none
  let callCount := (words.getD 0 0).toNat
  if callCount > (words.size - 1) / 5 then none
  let mut calls := #[]
  let mut cursor := 1
  for _ in [0:callCount] do
    let (call, next) ← parseCall words cursor
    calls := calls.push call
    cursor := next
  if cursor != words.size then none
  return calls

def collectEncoded (words : Array UInt64) : Array UInt64 :=
  match parseCalls words with
  | none => #[UInt64.ofNat 18446744073709551615]
  | some calls => Id.run do
    let mut result := #[]
    for call in calls do
      for word in collectCall call do
        result := result.push word
    return result

private def namedCall : Call := {
  arguments := #[
    { expression := 100, isLambdaLiteral := true, hasFunctionType := true, functionReturnType := 900 },
    { expression := 101, isLambdaLiteral := false, hasFunctionType := false, functionReturnType := 0 }
  ]
  parameters := #[
    { returnKind := 1, returnType := 902, returnSymbol := 0 },
    { returnKind := 2, returnType := 903, returnSymbol := 11 }
  ]
  mappings := #[(0, 1), (1, 0)]
  typeParameterSymbols := #[5, 11]
  substitutedTypes := #[50, 77]
}

theorem named_argument_uses_parameter_mapping_and_type_argument :
    collectCall namedCall = #[100, 11, 77] := by
  have lookup : (parameterIndexMap #[5, 11])[(11 : UInt64)]? = some 1 := by
    have branch (m : Std.HashMap UInt64 Nat) (n : Nat) :
        (if !m.contains (#[5, 11].getD n 0) then
          (pure (.yield (m.insert (#[5, 11].getD n 0) n)) : Id (ForInStep (Std.HashMap UInt64 Nat)))
        else pure (.yield m)) =
        pure (.yield (if !m.contains (#[5, 11].getD n 0) then m.insert (#[5, 11].getD n 0) n else m)) := by
      split <;> rfl
    simp only [parameterIndexMap, branch, Std.Legacy.Range.forIn_eq_forIn_range',
      List.forIn_pure_yield_eq_foldl]
    simp [List.range', Std.HashMap.mem_insert]
  change #[100, 11, (match (parameterIndexMap #[5, 11])[(11 : UInt64)]? with
    | some index => (#[50, 77] : Array UInt64).getD index 903
    | none => 900)] = #[100, 11, 77]
  rw [lookup]
  decide +kernel

private def expressionFallbackCall : Call := {
  arguments := #[
    { expression := 200, isLambdaLiteral := true, hasFunctionType := true, functionReturnType := 201 }
  ]
  parameters := #[{ returnKind := 2, returnType := 902, returnSymbol := 30 }]
  mappings := #[(0, 0)]
  typeParameterSymbols := #[30]
  substitutedTypes := #[]
}

theorem lambda_function_return_is_the_fallback :
    collectCall expressionFallbackCall = #[200, 30, 201] := by decide +kernel

private def declaredFallbackCall : Call := {
  arguments := #[
    { expression := 300, isLambdaLiteral := true, hasFunctionType := false, functionReturnType := 0 }
  ]
  parameters := #[{ returnKind := 2, returnType := 904, returnSymbol := 31 }]
  mappings := #[(0, 0)]
  typeParameterSymbols := #[31]
  substitutedTypes := #[]
}

theorem declared_return_is_the_final_fallback :
    collectCall declaredFallbackCall = #[300, 31, 904] := by decide +kernel

end ParserProofs.ErasedGenericReturnLambdaClaims
