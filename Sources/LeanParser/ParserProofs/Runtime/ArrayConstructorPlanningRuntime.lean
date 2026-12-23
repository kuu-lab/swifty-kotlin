import ParserProofs.ArrayConstructorPlanning

namespace ParserProofs.Runtime.ArrayConstructorCallPlan

open ParserProofs.ArrayConstructorCallPlan

structure WordInput where
  arity : Nat
  isBuiltin : Bool
  hasSpecialCallKind : Bool
  isFunction : Bool
  isSourceBacked : Bool
  isTopLevelKotlin : Bool
  hasReceiver : Bool
  parameterCount : Nat
  hasArrayName : Bool
  returnsArray : Bool
  firstLabel : UInt8
  firstIsLambdaLiteral : Bool
  secondLabel : UInt8
  secondIsLambdaLiteral : Bool

structure WordResult where
  selected : Bool
  sizeIndex : Nat
  hasInitializer : Bool
  initializerIndex : Nat
  deferInitializer : Bool

private def label : UInt8 → ArgumentLabel
  | 1 => .size
  | 2 => .init
  | _ => .positional

-- @describe word ParserProofs.Runtime.ArrayConstructorCallPlan.run
def run (input : WordInput) : WordResult :=
  match plan {
    arity := input.arity
    isBuiltin := input.isBuiltin
    hasSpecialCallKind := input.hasSpecialCallKind
    isFunction := input.isFunction
    isSourceBacked := input.isSourceBacked
    isTopLevelKotlin := input.isTopLevelKotlin
    hasReceiver := input.hasReceiver
    parameterCount := input.parameterCount
    hasArrayName := input.hasArrayName
    returnsArray := input.returnsArray
    first := ⟨label input.firstLabel, input.firstIsLambdaLiteral⟩
    second := ⟨label input.secondLabel, input.secondIsLambdaLiteral⟩
  } with
  | none => ⟨false, 0, false, 0, false⟩
  | some result =>
    ⟨true, result.sizeIndex, result.initializerIndex.isSome,
      result.initializerIndex.getD 0, result.deferInitializer⟩

end ParserProofs.Runtime.ArrayConstructorCallPlan

namespace ParserProofs.Runtime.ArrayConstructorTarget

open ParserProofs.ArrayConstructorTarget

structure Input where
  words : Array UInt64

structure Result where
  words : Array UInt64

private def readText (words : Array UInt64) (position : Nat) : Option (String × Nat) := do
  let lengthWord ← words[position]?
  let length := lengthWord.toNat
  if position + 1 + length > words.size then
    none
  else
    let rawBytes := (Array.range length).map fun offset => words[position + 1 + offset]!
    if rawBytes.any (fun word => word > 255) then
      none
    else
      let bytes := ByteArray.mk (rawBytes.map UInt64.toUInt8)
      let text ← String.fromUTF8? bytes
      some (text, position + 1 + length)

private def readScope (words : Array UInt64) (position : Nat) (count : Nat) : Option (Array ScopeCandidate × Nat) := do
  let mut candidates := #[]
  let mut offset := position
  for _ in [:count] do
    let hasFQNameWord ← words[offset]?
    let (firstNamespace, next) ← readText words (offset + 1)
    candidates := candidates.push ⟨hasFQNameWord == 1, firstNamespace⟩
    offset := next
  some (candidates, offset)

private def declarationKind (word : UInt64) : Option DeclarationKind :=
  match word with
  | 0 => some .other
  | 1 => some .function
  | 2 => some .constructor
  | 3 => some .typeAlias
  | _ => none

private def readDeclarationKinds (words : Array UInt64) (position : Nat) (count : Nat) : Option (Array DeclarationKind) := do
  if position + count != words.size then
    none
  else
    let mut kinds := #[]
    for index in [:count] do
      let kindWord ← words[position + index]?
      let kind ← declarationKind kindWord
      kinds := kinds.push kind
    some kinds

private def parseCandidates (words : Array UInt64) : Option (String × Array ScopeCandidate × Array DeclarationKind) := do
  if words[0]? != some 0 then
    none
  else
    let (calleeName, afterName) ← readText words 1
    let scopeCountWord ← words[afterName]?
    let (scope, afterScope) ← readScope words (afterName + 1) scopeCountWord.toNat
    let visibleCountWord ← words[afterScope]?
    let visibleKinds ← readDeclarationKinds words (afterScope + 1) visibleCountWord.toNat
    some (calleeName, scope, visibleKinds)

private def encodeCandidatePlan (plan : CandidatePlan) : Array UInt64 :=
  match plan with
  | .noMatch => #[1, 0, 0, 0]
  | .builtin kind => #[1, 1, kind.toUInt64, 0]
  | .aliases indices =>
    #[1, 2, 0, indices.size.toUInt64] ++ indices.map Nat.toUInt64

private def readTexts (words : Array UInt64) (position : Nat) (count : Nat) : Option (Array String × Nat) := do
  let mut values := #[]
  let mut offset := position
  for _ in [:count] do
    let (text, next) ← readText words offset
    values := values.push text
    offset := next
  some (values, offset)

private def readTypeParameters (words : Array UInt64) (position : Nat) (count : Nat) : Option (Array UInt64 × Nat) := do
  if position + count > words.size then
    none
  else
    some ((Array.range count).map fun index => words[position + index]!, position + count)

private def typeArgumentEvidence (tag : UInt64) (symbol : UInt64) : Option (Option TypeArgumentEvidence) :=
  match tag with
  | 0 => some none
  | 1 => some (some .star)
  | 2 => some (some (.value none))
  | 3 => some (some (.value (some symbol)))
  | _ => none

private def parseAliasExpansion (words : Array UInt64) : Option AliasExpansionEvidence := do
  if words[0]? != some 1 then
    none
  else
    let isClassTypeWord ← words[1]?
    let isNonNullWord ← words[2]?
    let fqNameCountWord ← words[3]?
    let (fqName, afterFQName) ← readTexts words 4 fqNameCountWord.toNat
    let (symbolName, afterSymbolName) ← readText words afterFQName
    let argumentTag ← words[afterSymbolName]?
    let argumentSymbol ← words[afterSymbolName + 1]?
    let firstArgument ← typeArgumentEvidence argumentTag argumentSymbol
    let typeParameterCountWord ← words[afterSymbolName + 2]?
    let (typeParameterSymbols, afterTypeParameters) ← readTypeParameters words (afterSymbolName + 3) typeParameterCountWord.toNat
    if afterTypeParameters != words.size then none else
      some ⟨isClassTypeWord == 1, isNonNullWord == 1, fqName, symbolName,
        firstArgument, typeParameterSymbols⟩

private def encodeAliasTarget (plan : Option AliasTargetPlan) : Array UInt64 :=
  match plan with
  | none => #[1, 0, 0, 0]
  | some result =>
    let elementTag := match result.elementType with
      | .none => 0
      | .expanded => 1
      | .any => 2
    #[1, 1, result.arrayKind.toUInt64, elementTag]

-- @describe word ParserProofs.Runtime.ArrayConstructorTarget.run
def run (input : Input) : Result :=
  match input.words.getD 0 2 with
  | 0 =>
    match parseCandidates input.words with
    | none => ⟨#[0]⟩
    | some (calleeName, scope, visibleKinds) =>
      ⟨encodeCandidatePlan (selectTarget calleeName scope visibleKinds)⟩
  | 1 =>
    match parseAliasExpansion input.words with
    | none => ⟨#[0]⟩
    | some evidence => ⟨encodeAliasTarget (planAliasExpansion evidence)⟩
  | _ => ⟨#[0]⟩

end ParserProofs.Runtime.ArrayConstructorTarget
