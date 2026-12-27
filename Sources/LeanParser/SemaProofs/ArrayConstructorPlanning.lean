namespace ParserProofs.ArrayConstructorCallPlan

inductive ArgumentLabel where
  | positional
  | size
  | init
  deriving DecidableEq

structure Argument where
  label : ArgumentLabel := .positional
  isLambdaLiteral : Bool := false

structure Input where
  arity : Nat
  isBuiltin : Bool := false
  hasSpecialCallKind : Bool := false
  isFunction : Bool := false
  isSourceBacked : Bool := false
  isTopLevelKotlin : Bool := false
  hasReceiver : Bool := false
  parameterCount : Nat := 0
  hasArrayName : Bool := false
  returnsArray : Bool := false
  first : Argument := {}
  second : Argument := {}

structure Plan where
  sizeIndex : Nat
  initializerIndex : Option Nat
  deferInitializer : Bool
  deriving DecidableEq

def isSourceBackedInitializer (input : Input) : Bool :=
  input.arity == 2 && !input.hasSpecialCallKind && input.isFunction &&
    input.isSourceBacked && input.isTopLevelKotlin && !input.hasReceiver &&
    input.parameterCount == input.arity && input.hasArrayName && input.returnsArray

def plan (input : Input) : Option Plan :=
  if input.isBuiltin || isSourceBackedInitializer input then
    match input.arity with
    | 1 => some ⟨0, none, false⟩
    | 2 =>
      let sizeIndex := if input.first.label == .size then 0 else
        if input.second.label == .size then 1 else 0
      let initializerIndex := if input.first.label == .init then 0 else 1
      if sizeIndex == initializerIndex then
        none
      else
        let initializer := if initializerIndex == 0 then input.first else input.second
        some ⟨sizeIndex, some initializerIndex, initializer.isLambdaLiteral⟩
    | _ => none
  else
    none

end ParserProofs.ArrayConstructorCallPlan

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.ArrayConstructorTarget

inductive DeclarationKind where
  | other
  | function
  | constructor
  | typeAlias
  deriving DecidableEq, Repr

structure ScopeCandidate where
  hasFQName : Bool
  firstNamespace : String
  deriving DecidableEq, Repr

inductive CandidatePlan where
  | noMatch
  | builtin (arrayKind : Nat)
  | aliases (indices : Array Nat)
  deriving DecidableEq, Repr

def arrayLikeKind : String → Option Nat
  | "Array" => some 0
  | "BooleanArray" => some 1
  | "ByteArray" => some 2
  | "CharArray" => some 3
  | "DoubleArray" => some 4
  | "FloatArray" => some 5
  | "IntArray" => some 6
  | "LongArray" => some 7
  | "ShortArray" => some 8
  | "UByteArray" => some 9
  | "UIntArray" => some 10
  | "ULongArray" => some 11
  | "UShortArray" => some 12
  | _ => none

def selectTarget (calleeName : String) (scope : Array ScopeCandidate)
    (visibleKinds : Array DeclarationKind) : CandidatePlan :=
  match arrayLikeKind calleeName with
  | some kind =>
    if scope.any (fun candidate => candidate.hasFQName && candidate.firstNamespace != "kotlin") then
      .noMatch
    else
      .builtin kind
  | none =>
    if visibleKinds.any (fun kind => kind == .function || kind == .constructor) then
      .noMatch
    else
      .aliases ((Array.range visibleKinds.size).filterMap fun index =>
        if visibleKinds[index]? == some .typeAlias then some index else none)

inductive TypeArgumentEvidence where
  | star
  | value (typeParameterSymbol : Option UInt64)
  deriving DecidableEq, Repr

structure AliasExpansionEvidence where
  isClassType : Bool
  isNonNull : Bool
  fqName : Array String
  symbolName : String
  firstArgument : Option TypeArgumentEvidence
  typeParameterSymbols : Array UInt64
  deriving DecidableEq, Repr

inductive ElementTypePlan where
  | none
  | expanded
  | any
  deriving DecidableEq, Repr

structure AliasTargetPlan where
  arrayKind : Nat
  elementType : ElementTypePlan
  deriving DecidableEq, Repr

def planAliasExpansion (evidence : AliasExpansionEvidence) : Option AliasTargetPlan := do
  if !evidence.isClassType || !evidence.isNonNull || evidence.fqName.size != 2 then
    none
  else if evidence.fqName[0]? != some "kotlin" then
    none
  else
    let kind ← arrayLikeKind evidence.symbolName
    let elementType ← if kind != 0 then
      some .none
    else
      match evidence.firstArgument with
      | none => some .none
      | some .star => some .any
      | some (.value typeParameterSymbol) =>
        if typeParameterSymbol.any (fun symbol => evidence.typeParameterSymbols.contains symbol) then
          some .none
        else
          some .expanded
    some ⟨kind, elementType⟩

end ParserProofs.ArrayConstructorTarget
end

section
namespace ParserProofs.ArraySourceBackedCandidates

structure Candidate where
  symbol : UInt64
  hasTypeParameters : Bool
  hasVararg : Bool
  isSuspend : Bool
  receiverType : UInt64
  contextReceiverTypes : Array UInt64
  parameterTypes : Array UInt64
  labelMatches : Bool
  deriving BEq, DecidableEq, Repr

structure Request where
  userCandidates : List Candidate
  sourceCandidates : List Candidate
  shadowedSignatureArity : Nat
  deriving BEq, DecidableEq, Repr

def sameSignature (user source : Candidate) : Bool :=
  !user.hasTypeParameters &&
    !source.hasTypeParameters &&
    !user.hasVararg &&
    !source.hasVararg &&
    user.isSuspend == source.isSuspend &&
    user.receiverType == source.receiverType &&
    user.contextReceiverTypes == source.contextReceiverTypes &&
    user.parameterTypes == source.parameterTypes &&
    user.labelMatches

def signatureArityCanShadow (supplied formal : Nat) : Bool :=
  supplied > 0 && supplied <= formal && (supplied > 1 || formal == 1)

def isSuppressed (request : Request) (source : Candidate) : Bool :=
  request.userCandidates.any fun user =>
    user.symbol == source.symbol ||
      (signatureArityCanShadow request.shadowedSignatureArity source.parameterTypes.size &&
        source.labelMatches &&
        sameSignature user source)

def collect (request : Request) : List UInt64 :=
  request.userCandidates.map Candidate.symbol ++
    (request.sourceCandidates.filter fun source => !isSuppressed request source).map Candidate.symbol

theorem user_candidates_precede_sources (request : Request) :
    collect request =
      request.userCandidates.map Candidate.symbol ++
        (request.sourceCandidates.filter fun source => !isSuppressed request source).map Candidate.symbol := rfl

private def baseUser : Candidate :=
  { symbol := 1,
    hasTypeParameters := false,
    hasVararg := false,
    isSuspend := false,
    receiverType := 10,
    contextReceiverTypes := #[],
    parameterTypes := #[20],
    labelMatches := true }

private def baseSource : Candidate :=
  { baseUser with symbol := 2 }

private def singleRequest (user source : Candidate) (shadowedSignatureArity : Nat) : Request :=
  { userCandidates := [user]
    sourceCandidates := [source]
    shadowedSignatureArity := shadowedSignatureArity }

theorem equal_char_array_sum_of_signature_suppresses_source :
    collect (singleRequest baseUser baseSource 1) = [1] := rfl

theorem duplicate_symbol_is_suppressed_without_signature_matching :
    collect (singleRequest baseUser baseUser 0) = [1] := rfl

theorem named_argument_mismatch_keeps_source :
    collect (singleRequest { baseUser with labelMatches := false } baseSource 1) = [1, 2] := rfl

theorem vararg_user_candidate_keeps_source :
    collect (singleRequest { baseUser with hasVararg := true } baseSource 1) = [1, 2] := rfl

theorem suspend_mismatch_keeps_source :
    collect (singleRequest { baseUser with isSuspend := true } baseSource 1) = [1, 2] := rfl

theorem receiver_type_mismatch_keeps_source :
    collect (singleRequest { baseUser with receiverType := 11 } baseSource 1) = [1, 2] := rfl

theorem parameter_type_mismatch_keeps_source :
    collect (singleRequest { baseUser with parameterTypes := #[21] } baseSource 1) = [1, 2] := rfl

theorem exact_two_argument_shape_shadows_lower_tier :
    collect (singleRequest { baseUser with parameterTypes := #[20, 30] }
      { baseSource with parameterTypes := #[20, 30] } 2) = [1] := rfl

theorem eligible_defaulted_parameter_shadows_lower_tier :
    collect (singleRequest { baseUser with parameterTypes := #[20, 30, 40] }
      { baseSource with parameterTypes := #[20, 30, 40] } 2) = [1] := rfl

theorem required_omitted_parameter_does_not_shadow_lower_tier :
    collect (singleRequest { baseUser with parameterTypes := #[20, 30, 40], labelMatches := false }
      { baseSource with parameterTypes := #[20, 30, 40] } 2) = [1, 2] := rfl

theorem different_full_signatures_do_not_shadow_lower_tier :
    collect (singleRequest { baseUser with parameterTypes := #[20, 30] }
      { baseSource with parameterTypes := #[20, 30, 40] } 2) = [1, 2] := rfl

theorem different_omitted_types_do_not_shadow_lower_tier :
    collect (singleRequest { baseUser with parameterTypes := #[20, 30, 41] }
      { baseSource with parameterTypes := #[20, 30, 40] } 2) = [1, 2] := rfl

end ParserProofs.ArraySourceBackedCandidates
end

end
