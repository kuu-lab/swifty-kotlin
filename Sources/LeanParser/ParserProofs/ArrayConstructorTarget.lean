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
