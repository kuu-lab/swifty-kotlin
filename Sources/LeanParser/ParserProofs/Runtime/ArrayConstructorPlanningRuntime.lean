import SemaProofs.ArrayConstructorPlanning
import Std.Data.HashSet.Basic

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
end

section
namespace ParserProofs.Runtime.ArraySourceBackedCandidatesScan

open ParserProofs.ArraySourceBackedCandidates

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private structure SignatureKey where
  isSuspend : Bool
  receiverType : UInt64
  contextReceiverTypes : Array UInt64
  parameterTypes : Array UInt64
  deriving BEq

private def mixHash (hash value : UInt64) : UInt64 :=
  (hash ^^^ value) * 1099511628211

private def hashWords (seed : UInt64) (values : Array UInt64) : UInt64 :=
  values.foldl mixHash seed

private instance : Hashable SignatureKey where
  hash key :=
    let base : UInt64 := 14695981039346656037
    let withSuspend := mixHash base (if key.isSuspend then 1 else 0)
    let withReceiver := mixHash withSuspend key.receiverType
    let contextSeed := mixHash withReceiver (UInt64.ofNat key.contextReceiverTypes.size)
    let withContexts := hashWords contextSeed key.contextReceiverTypes
    let parameterSeed := mixHash withContexts (UInt64.ofNat key.parameterTypes.size)
    hashWords parameterSeed key.parameterTypes

private def signatureKey (candidate : Candidate) : SignatureKey := {
  isSuspend := candidate.isSuspend,
  receiverType := candidate.receiverType,
  contextReceiverTypes := candidate.contextReceiverTypes,
  parameterTypes := candidate.parameterTypes
}

private def collectFast (request : Request) : Array UInt64 := Id.run do
  let mut userSymbols : Std.HashSet UInt64 := {}
  let mut matchingSignatures : Std.HashSet SignatureKey := {}
  let mut output : Array UInt64 :=
    Array.mkEmpty (request.userCandidates.length + request.sourceCandidates.length)
  for user in request.userCandidates do
    userSymbols := userSymbols.insert user.symbol
    if !user.hasTypeParameters && !user.hasVararg && user.labelMatches then
      matchingSignatures := matchingSignatures.insert (signatureKey user)
    output := output.push user.symbol
  for source in request.sourceCandidates do
    let signatureSuppressed :=
      ParserProofs.ArraySourceBackedCandidates.signatureArityCanShadow
        request.shadowedSignatureArity source.parameterTypes.size &&
        source.labelMatches &&
        !source.hasTypeParameters &&
        !source.hasVararg &&
        matchingSignatures.contains (signatureKey source)
    if !userSymbols.contains source.symbol && !signatureSuppressed then
      output := output.push source.symbol
  return output

private def readValues (values : Array UInt64) (start count : Nat) : Array UInt64 :=
  (List.range count).map (fun offset => inputAt values (start + offset)) |>.toArray

private def decodeCandidate (values : Array UInt64) (offset : Nat) :
    Option (ParserProofs.ArraySourceBackedCandidates.Candidate × Nat) := do
  if offset > values.size || values.size - offset < 6 then none
  let symbol := inputAt values offset
  let hasTypeParameters := inputAt values (offset + 1) != 0
  let hasVararg := inputAt values (offset + 2) != 0
  let isSuspend := inputAt values (offset + 3) != 0
  let receiverType := inputAt values (offset + 4)
  let contextCount := (inputAt values (offset + 5)).toNat
  let contextStart := offset + 6
  if contextCount > values.size - contextStart then none
  let parameterCountIndex := contextStart + contextCount
  if parameterCountIndex >= values.size then none
  let parameterCount := (inputAt values parameterCountIndex).toNat
  let parameterStart := parameterCountIndex + 1
  if parameterCount > values.size - parameterStart then none
  let labelIndex := parameterStart + parameterCount
  if labelIndex >= values.size then none
  let labelMatches := inputAt values labelIndex != 0
  let candidate : ParserProofs.ArraySourceBackedCandidates.Candidate := {
    symbol := symbol,
    hasTypeParameters := hasTypeParameters,
    hasVararg := hasVararg,
    isSuspend := isSuspend,
    receiverType := receiverType,
    contextReceiverTypes := readValues values contextStart contextCount,
    parameterTypes := readValues values parameterStart parameterCount,
    labelMatches := labelMatches
  }
  pure (candidate, labelIndex + 1)

private def decodeCandidates (values : Array UInt64) : Nat → Nat →
    Option (List ParserProofs.ArraySourceBackedCandidates.Candidate × Nat)
  | 0, offset => some ([], offset)
  | count + 1, offset => do
      let (candidate, afterCandidate) ← decodeCandidate values offset
      let (rest, afterRest) ← decodeCandidates values count afterCandidate
      pure (candidate :: rest, afterRest)

private def decodeRequest (values : Array UInt64) :
    Option ParserProofs.ArraySourceBackedCandidates.Request := do
  if values.size < 3 then none
  let userCount := (inputAt values 0).toNat
  let sourceCount := (inputAt values 1).toNat
  let shadowedSignatureArity := (inputAt values 2).toNat
  let (userCandidates, afterUsers) ← decodeCandidates values userCount 3
  let (sourceCandidates, afterSources) ← decodeCandidates values sourceCount afterUsers
  if afterSources != values.size then none
  pure {
    userCandidates := userCandidates,
    sourceCandidates := sourceCandidates,
    shadowedSignatureArity := shadowedSignatureArity
  }

-- @describe word ParserProofs.Runtime.ArraySourceBackedCandidatesScan.run
def run (input : Input) : Result :=
  match decodeRequest input.values with
  | none => ⟨0, #[]⟩
  | some request =>
      ⟨1, collectFast request⟩

end ParserProofs.Runtime.ArraySourceBackedCandidatesScan
end
