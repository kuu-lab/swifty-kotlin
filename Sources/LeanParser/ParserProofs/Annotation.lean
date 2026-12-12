import ParserProofs.GeneratedEnumCodes

set_option warningAsError true

namespace ParserProofs.AnnotationConstant

open ParserProofs.GeneratedEnumCodes

abbrev SymbolKind := Nat

inductive Node where
  | invalid
  | folded
  | nameRef (symbol owner : SymbolKind)
  | callableRef (classMember : Bool) (receiver : SymbolKind)
  | call (symbol owner callee calleeOwner : SymbolKind)
      (kotlinTopLevel arrayFactoryName : Bool) (argumentCount : Nat)

def isEnumField (symbol owner : SymbolKind) : Bool :=
  symbol == annotationSymbolKindField && owner == annotationSymbolKindEnumClass

def isClassLiteralReceiver (kind : SymbolKind) : Bool :=
  kind == annotationSymbolKindClass || kind == annotationSymbolKindInterface
    || kind == annotationSymbolKindObject || kind == annotationSymbolKindEnumClass
    || kind == annotationSymbolKindAnnotationClass || kind == annotationSymbolKindTypeAlias

private def allArguments [Monad m] (test : Nat → m Bool) (index : Nat) : Nat → m Bool
  | 0 => pure true
  | count + 1 => do
    if ← test index then allArguments test (index + 1) count
    else pure false

def visit [Monad m] (readNode : UInt32 → m Node) (readArgument : UInt32 → Nat → m UInt32)
    (id : UInt32) : Nat → m Bool
  | 0 => pure false
  | fuel + 1 => do
    match ← readNode id with
    | .invalid => return false
    | .folded => return true
    | .nameRef symbol owner => return isEnumField symbol owner
    | .callableRef classMember receiver => return classMember && isClassLiteralReceiver receiver
    | .call symbol owner callee calleeOwner kotlinTopLevel arrayFactoryName argumentCount =>
      if argumentCount == 0 && isEnumField symbol owner then return true
      let isArrayFactory := kotlinTopLevel && arrayFactoryName
      let isAnnotationConstructor := callee == annotationSymbolKindConstructor
        && calleeOwner == annotationSymbolKindAnnotationClass
      if isArrayFactory || isAnnotationConstructor then
        allArguments (fun index => do
          let argument ← readArgument id index
          visit readNode readArgument argument fuel) 0 argumentCount
      else return false

def isConstant [Monad m] (readNode : UInt32 → m Node) (readArgument : UInt32 → Nat → m UInt32)
    (root : UInt32) : m Bool :=
  visit readNode readArgument root 64

theorem visit_exhausted [Monad m] (readNode : UInt32 → m Node)
    (readArgument : UInt32 → Nat → m UInt32) (id : UInt32) :
    visit readNode readArgument id 0 = pure false := rfl

end ParserProofs.AnnotationConstant

namespace ParserProofs.AnnotationMemberType

open ParserProofs.GeneratedEnumCodes

structure TypeNode where
  kind : Nat
  nullability : Nat
  projection : Nat
  parent : Nat
  fqOffset : Nat
  fqLength : Nat
  deriving Repr, DecidableEq

def fixedWidth : Nat := 9
def noParent : Nat := 65535

def uint16 (lo hi : UInt8) : Nat := lo.toNat + hi.toNat * 256

def parseNode (bytes : List UInt8) (offset : Nat) : TypeNode :=
  let byteAt n := (bytes.drop (offset + n)).headD 0
  ⟨(byteAt 0).toNat, (byteAt 1).toNat, (byteAt 2).toNat,
    uint16 (byteAt 3) (byteAt 4), uint16 (byteAt 5) (byteAt 6), uint16 (byteAt 7) (byteAt 8)⟩

def parseNodes (bytes : List UInt8) : Nat → List TypeNode
  | 0 => []
  | count + 1 =>
    parseNode bytes (count * fixedWidth) :: parseNodes bytes count

def fqBytes (bytes : List UInt8) (node : TypeNode) : List UInt8 :=
  (bytes.drop node.fqOffset).take node.fqLength

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList

def nonNull (node : TypeNode) : Bool := node.nullability == nullabilityNonNull

def directChildren (nodes : List TypeNode) (parent : Nat) : List (Nat × TypeNode) :=
  nodes.zipIdx.filterMap fun (node, index) =>
    if node.parent == parent then some (index, node) else none

def isPrimitiveArrayName (fq : List UInt8) : Bool :=
  [utf8 "kotlin.IntArray", utf8 "kotlin.LongArray", utf8 "kotlin.ShortArray", utf8 "kotlin.ByteArray",
    utf8 "kotlin.BooleanArray", utf8 "kotlin.CharArray", utf8 "kotlin.FloatArray", utf8 "kotlin.DoubleArray",
    utf8 "kotlin.UIntArray", utf8 "kotlin.ULongArray", utf8 "kotlin.UShortArray", utf8 "kotlin.UByteArray"].contains fq

def validNode (bytes : List UInt8) (nodes : List TypeNode) (index : Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    let node := nodes.getD index ⟨annotationMemberTypeNodeKindOther, 1, 0, noParent, 0, 0⟩
    if node.kind == annotationMemberTypeNodeKindPrimitive || node.kind == annotationMemberTypeNodeKindString then
      node.nullability == nullabilityNonNull
    else if node.kind == annotationMemberTypeNodeKindKClass then
      true
    else if node.kind == annotationMemberTypeNodeKindEnumClass
        || node.kind == annotationMemberTypeNodeKindAnnotationClass then
      node.nullability == nullabilityNonNull
    else if node.kind == annotationMemberTypeNodeKindClass then
      if node.nullability != nullabilityNonNull then false
      else
        let fq := (bytes.drop node.fqOffset).take node.fqLength
        if isPrimitiveArrayName fq then true
        else if fq == utf8 "kotlin.Array" then
          match directChildren nodes index with
          | [(childIndex, child)] =>
            child.projection == 1 && validNode bytes nodes childIndex fuel
          | _ => false
        else false
    else if node.kind == annotationMemberTypeNodeKindInterface then
      node.nullability == nullabilityNonNull
        && fqBytes bytes ⟨annotationMemberTypeNodeKindInterface, node.nullability, 0, noParent,
          node.fqOffset, node.fqLength⟩ == utf8 "kotlin.reflect.KClass"
    else false

def isLegal (bytes : List UInt8) (nodeCount : Nat) : Bool :=
  let nodes := (parseNodes bytes nodeCount).reverse
  nodeCount > 0 && validNode bytes nodes 0 (nodeCount + 1)

theorem non_null_primitive_and_string_are_legal_instance :
    validNode [] [⟨0, 0, 0, noParent, 0, 0⟩] 0 1 = true ∧
    validNode [] [⟨1, 0, 0, noParent, 0, 0⟩] 0 1 = true ∧
    validNode [] [⟨0, 1, 0, noParent, 0, 0⟩] 0 1 = false ∧
    validNode [] [⟨1, 1, 0, noParent, 0, 0⟩] 0 1 = false := by native_decide

theorem kotlin_array_invariant_recurses_instance :
    let arrayName := utf8 "kotlin.Array"
    let arrayNode : TypeNode := ⟨5, 0, 0, noParent, 0, arrayName.length⟩
    let enumNode : TypeNode := ⟨3, 0, 1, 0, 0, 0⟩
    let projectedEnumNode : TypeNode := ⟨3, 0, 2, 0, 0, 0⟩
    validNode arrayName [arrayNode, enumNode] 0 2 = true ∧
    validNode arrayName [arrayNode, projectedEnumNode] 0 2 = false := by native_decide

theorem primitive_array_names_are_legal_instance :
    isPrimitiveArrayName (utf8 "kotlin.IntArray") = true ∧
    isPrimitiveArrayName (utf8 "kotlin.String") = false := by native_decide

end ParserProofs.AnnotationMemberType

namespace ParserProofs.AnnotationRetention

abbrev Spelling := List UInt32

structure EntryImport where
  visibleName : Spelling
  path : List Spelling

inductive Kind where
  | runtime
  | source
  | binary
  deriving DecidableEq, Repr

structure Decision where
  kind : Kind
  prefixLength : Nat
  replacement : Option String
  deriving DecidableEq, Repr

private def spelling (text : String) : Spelling :=
  text.toList.map Char.val

private def equalsSign : UInt32 := '='.val
private def dot : UInt32 := '.'.val

private def trim (value : Spelling) : Spelling :=
  let whitespace := fun scalar => scalar &&& 0x400000 != 0
  ((value.dropWhile whitespace).reverse.dropWhile whitespace).reverse

private def enclosed : Spelling → Nat → Bool
  | [], depth => depth == 1
  | char :: rest, depth =>
    let next :=
      if char == '('.val then depth + 1
      else if char == ')'.val then depth - 1
      else depth
    next != 0 && enclosed rest next

private def unwrap : Nat → Spelling → Spelling
  | fuel + 1, first :: rest =>
    if first != '('.val then first :: rest else
      match rest.reverse with
      | last :: innerReversed =>
        let inner := innerReversed.reverse
        if last == ')'.val && enclosed inner 1 then unwrap fuel (trim inner)
        else first :: rest
      | [] => [first]
  | _, value => value

private def argumentValue (argument : Spelling) : Spelling :=
  let nonempty := argument.dropWhile (· == equalsSign)
  let (first, suffix) := nonempty.span (· != equalsSign)
  let value :=
    match first, suffix with
    | [], _ => argument
    | _, _ :: next :: rest => next :: rest
    | _, _ => first
  unwrap value.length (trim value)

private def knownKind (entry : Spelling) : Option Kind :=
  if entry == spelling "SOURCE" then some .source
  else if entry == spelling "BINARY" then some .binary
  else if entry == spelling "RUNTIME" then some .runtime
  else none

private def findEntry (value : Spelling) : List EntryImport → Option Spelling
  | [] => none
  | entryImport :: rest =>
    match entryImport.path with
    | [pkg, annotation, enumName, entry] =>
      if entryImport.visibleName == value && pkg == spelling "kotlin" &&
          annotation == spelling "annotation" && enumName == spelling "AnnotationRetention" then
        some entry
      else findEntry value rest
    | _ => findEntry value rest

private def canonicalEntry (value : Spelling) (imports : List EntryImport) : Option String := do
  if value.contains dot then none else
    let entry ← findEntry value imports
    if entry == value then none else
      let kind ← knownKind entry
      let name := match kind with
        | .runtime => "RUNTIME"
        | .source => "SOURCE"
        | .binary => "BINARY"
      some ("kotlin.annotation.AnnotationRetention." ++ name)

def decide (argument : Spelling) (imports : List EntryImport) : Decision :=
  let value := argumentValue argument
  let lastPart := ((value.reverse.dropWhile (· == dot)).takeWhile (· != dot)).reverse
  let (name, suffix) := argument.span (· != equalsSign)
  ⟨(knownKind lastPart).getD .runtime, if suffix.isEmpty then 0 else name.length + 1,
    canonicalEntry value imports⟩

end ParserProofs.AnnotationRetention

/-!
# Annotation string literal delimiter stripping (KUU-4979)

Decides how one pair of delimiters is stripped from a string literal stored in
annotation metadata, depending on provenance (canonical or legacy annotation
tokens). The input is the UTF-8 byte list of the literal; every delimiter byte
is ASCII, so byte-level arithmetic matches the character-level arithmetic of
the original Swift implementation: content boundaries are fixed by ASCII
prefixes and suffixes, and multi-byte characters can only appear strictly
inside the content.

Fixed by evaluation below: canonical regular/raw/empty extraction, quotes and
dollar signs inside content, legacy double-wrapped regular and raw forms,
legacy empty forms, the single-delimiter synthetic fallback, and the
provenance-divergent interpretation of identical input text.
-/

namespace ParserProofs.AnnotationStringLiteral

private def dollar : UInt8 := 0x24
private def quote : UInt8 := 0x22
private def squote : UInt8 := 0x27

private def countDollars : List UInt8 → Nat
  | b :: rest => if b == dollar then 1 + countDollars rest else 0
  | [] => 0

private def startsWith (bytes pre : List UInt8) : Bool :=
  pre.isPrefixOf bytes

private def endsWith (bytes suffix : List UInt8) : Bool :=
  suffix.isSuffixOf bytes

private def replicate (n : Nat) (b : UInt8) : List UInt8 :=
  List.replicate n b

structure Extraction where
  start : Nat
  stop : Nat
  isRaw : Bool
  deriving DecidableEq, Repr

/-- Canonical representation: one delimiter pair, optional multi-dollar prefix. -/
def extractCanonical (bytes : List UInt8) : Option Extraction :=
  let dollars := countDollars bytes
  let rawPrefix := replicate dollars dollar ++ [quote, quote, quote]
  if startsWith bytes rawPrefix then
    if bytes.length >= rawPrefix.length + 3 && endsWith bytes [quote, quote, quote] then
      some { start := rawPrefix.length, stop := bytes.length - 3, isRaw := true }
    else
      none
  else
    match bytes.drop dollars with
    | q :: _ =>
      if (q == quote || q == squote) && bytes.length - dollars >= 2 && bytes.getLast? == some q then
        some { start := dollars + 1, stop := bytes.length - 1, isRaw := false }
      else
        none
    | [] => none

/-- Legacy annotation tokens: historical reconstruction double-wrapped every
    segment and repeated multi-dollar prefixes on closing delimiters. -/
def extractLegacy (bytes : List UInt8) : Option Extraction :=
  let dollars := countDollars bytes
  match bytes.drop dollars with
  | [] => none
  | q :: _ =>
    if !(q == quote || q == squote) then none
    else
      let ds := replicate dollars dollar
      let rawPrefix := ds ++ replicate 4 q
      let rawSuffix := [q] ++ ds ++ replicate 3 q
      let emptyRaw := ds ++ replicate 3 q ++ ds ++ replicate 3 q
      if bytes == emptyRaw then
        some { start := bytes.length / 2, stop := bytes.length / 2, isRaw := true }
      else if startsWith bytes rawPrefix && endsWith bytes rawSuffix then
        let start := rawPrefix.length
        let stop := bytes.length - rawSuffix.length
        some { start := start, stop := if start <= stop then stop else start, isRaw := true }
      else
        let regularPrefix := ds ++ replicate 2 q
        let regularSuffix := [q] ++ ds ++ [q]
        if startsWith bytes regularPrefix && endsWith bytes regularSuffix then
          let start := regularPrefix.length
          let stop := bytes.length - regularSuffix.length
          some { start := start, stop := if start <= stop then stop else start, isRaw := false }
        else
          let emptyRegular := ds ++ [q] ++ ds ++ [q]
          if bytes == emptyRegular then
            some { start := bytes.length / 2, stop := bytes.length / 2, isRaw := false }
          else
            let singlePrefix := ds ++ [q]
            if bytes.length > singlePrefix.length && startsWith bytes singlePrefix &&
                endsWith bytes [q] then
              some { start := singlePrefix.length, stop := bytes.length - 1, isRaw := false }
            else
              none

def extract (bytes : List UInt8) (legacy : Bool) : Option Extraction :=
  if legacy then extractLegacy bytes else extractCanonical bytes

private def ascii (s : String) : List UInt8 :=
  s.toList.map fun c => UInt8.ofNat c.toNat

-- Canonical: regular quoted strings strip one quote pair, content keeps
-- inner quotes and dollar signs.
theorem canonical_regular :
    extractCanonical (ascii "\"abc\"") = some { start := 1, stop := 4, isRaw := false } ∧
    extractCanonical (ascii "\"\"") = some { start := 1, stop := 1, isRaw := false } ∧
    extractCanonical (ascii "'x'") = some { start := 1, stop := 2, isRaw := false } := by native_decide

-- Canonical: multi-dollar raw strings strip one triple-quote pair.
theorem canonical_raw_multidollar :
    extractCanonical (ascii "$$\"\"\"A\\nB\"\"\"") =
      some { start := 5, stop := 9, isRaw := true } ∧
    extractCanonical (ascii "$$\"\"\"\"\"\"") =
      some { start := 5, stop := 5, isRaw := true } ∧
    extractCanonical (ascii "\"\"\" \"quoted\" \"\"\"") =
      some { start := 3, stop := 13, isRaw := true } := by native_decide

-- Canonical: raw content keeps leading quotes (identical quote counts do not
-- erase content).
theorem canonical_raw_keeps_inner_quotes :
    extractCanonical (ascii "\"\"\"\"quoted\"\"\"\"") =
      some { start := 3, stop := 11, isRaw := true } := by native_decide

-- Legacy: double-wrapped regular and raw forms round-trip.
theorem legacy_wrapped_forms :
    extractLegacy (ascii "\"\"abc\"\"") = some { start := 2, stop := 5, isRaw := false } ∧
    extractLegacy (ascii "$$\"\"abc\"$$\"") = some { start := 4, stop := 7, isRaw := false } ∧
    extractLegacy (ascii "\"\"\"\"A\\nB\"\"\"\"\"") = some { start := 4, stop := 9, isRaw := true } := by native_decide

-- Legacy: empty raw and empty regular multi-dollar forms.
theorem legacy_empty_forms :
    extractLegacy (ascii "$$\"\"\"$$\"\"\"") = some { start := 5, stop := 5, isRaw := true } ∧
    extractLegacy (ascii "$$\"$$\"") = some { start := 3, stop := 3, isRaw := false } := by native_decide

-- Provenance diverges on identical input text.
theorem provenance_diverges_on_same_input :
    extract (ascii "\"\"\"\"quoted\"\"\"\"") false =
      some { start := 3, stop := 11, isRaw := true } ∧
    extract (ascii "\"\"\"\"quoted\"\"\"\"") true =
      some { start := 4, stop := 10, isRaw := true } := by native_decide

end ParserProofs.AnnotationStringLiteral

namespace ParserProofs.AnnotationSymbolResolution

inductive Probe where
  | lexical (owner depth : Nat)
  | explicitImport (index : Nat)
  | samePackage
  | importedMember (index : Nat)
  | qualifiedWildcardMember (index : Nat)
  | absolute
  | defaultImport (index : Nat)
  | globalShortName
  deriving DecidableEq, Repr

structure ImportHeader where
  matchesName : Bool
  isWildcard : Bool

structure Search (m : Type → Type) (symbol : Type) where
  packageDepth : Nat
  ownerCount : Nat
  importCount : Nat
  qualified : Bool
  allowGlobalShortName : Bool
  ownerDepth : Nat → m Nat
  importHeader : Nat → m ImportHeader
  defaultImportCount : Unit → m Nat
  lookup : Probe → m (Option symbol)

def resolve [Monad m] (search : Search m symbol) : m (Option symbol) := do
  for owner in [:search.ownerCount] do
    let depth ← search.ownerDepth owner
    for offset in [:(depth - search.packageDepth)] do
      if let some symbol ← search.lookup (.lexical owner (depth - offset)) then
        return some symbol
  for index in [:search.importCount] do
    let header ← search.importHeader index
    if !header.isWildcard && header.matchesName then
      if let some symbol ← search.lookup (.explicitImport index) then
        return some symbol
  if let some symbol ← search.lookup .samePackage then
    return some symbol
  if search.qualified then
    for index in [:search.importCount] do
      if (← search.importHeader index).isWildcard then
        if let some symbol ← search.lookup (.qualifiedWildcardMember index) then
          return some symbol
    return ← search.lookup .absolute
  for index in [:search.importCount] do
    if (← search.importHeader index).matchesName then
      if let some symbol ← search.lookup (.explicitImport index) then
        return some symbol
    if let some symbol ← search.lookup (.importedMember index) then
      return some symbol
  for index in [:(← search.defaultImportCount ())] do
    if let some symbol ← search.lookup (.defaultImport index) then
      return some symbol
  if search.allowGlobalShortName then
    return ← search.lookup .globalShortName
  return none

end ParserProofs.AnnotationSymbolResolution

namespace ParserProofs.AnnotationTypeArgumentPlan

def actionSkip : Nat := 0
def actionInvalid : Nat := 1
def actionResolve : Nat := 2
def maxVariancePrefix : Nat := 2

structure ArgumentInput where
  variance : Nat
  bodyState : Nat
  singleStar : Bool
  hasRange : Bool
  rangeStart : Nat
  rangeEnd : Nat
  deriving Repr, DecidableEq

structure ArgumentDecision where
  action : Nat
  hasRange : Bool
  rangeStart : Nat
  rangeEnd : Nat
  deriving Repr, DecidableEq

structure Input where
  constructorKind : Nat
  aliasParameterCount : Nat
  nominalParameterCount : Nat
  lessThanStart : Nat
  lessThanEnd : Nat
  arguments : List ArgumentInput
  deriving Repr, DecidableEq

structure Plan where
  expectedCount : Nat
  hasArityMismatch : Bool
  lessThanStart : Nat
  lessThanEnd : Nat
  arguments : List ArgumentDecision
  deriving Repr, DecidableEq

def expectedCount (constructorKind aliasParameterCount nominalParameterCount : Nat) : Nat :=
  if constructorKind == 1 then aliasParameterCount else nominalParameterCount

def decideArgument (argument : ArgumentInput) : ArgumentDecision :=
  let action :=
    if argument.variance > maxVariancePrefix then actionInvalid
    else if argument.singleStar then actionSkip
    else if argument.bodyState == 2 then actionResolve
    else actionInvalid
  { action := action
    hasRange := argument.hasRange
    rangeStart := argument.rangeStart
    rangeEnd := argument.rangeEnd }

def plan (input : Input) : Plan :=
  let expected := expectedCount input.constructorKind input.aliasParameterCount input.nominalParameterCount
  { expectedCount := expected
    hasArityMismatch := input.arguments.length != expected
    lessThanStart := input.lessThanStart
    lessThanEnd := input.lessThanEnd
    arguments := input.arguments.map decideArgument }

theorem alias_arity_uses_resolved_alias_parameters_instance :
    expectedCount 1 2 7 = 2 ∧ expectedCount 0 2 7 = 7 := by native_decide

def aliasOneArgument : Input := { constructorKind := 1, aliasParameterCount := 1, nominalParameterCount := 2, lessThanStart := 10, lessThanEnd := 11, arguments := [{ variance := 0, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 11, rangeEnd := 14 }] }

def nominalOneArgument : Input := { constructorKind := 0, aliasParameterCount := 1, nominalParameterCount := 2, lessThanStart := 10, lessThanEnd := 11, arguments := [{ variance := 0, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 11, rangeEnd := 14 }] }

theorem arity_mismatch_is_selected_from_the_resolved_constructor_instance :
    (plan aliasOneArgument).hasArityMismatch = false ∧ (plan nominalOneArgument).hasArityMismatch = true := by
  native_decide

def projectedAndStarArguments : Input := { constructorKind := 0, aliasParameterCount := 0, nominalParameterCount := 4, lessThanStart := 20, lessThanEnd := 21, arguments := [
  { variance := 1, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 21, rangeEnd := 24 },
  { variance := 2, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 25, rangeEnd := 28 },
  { variance := 0, bodyState := 0, singleStar := true, hasRange := true, rangeStart := 29, rangeEnd := 30 }] }

theorem variance_and_star_arguments_preserve_their_individual_actions_instance :
    (plan projectedAndStarArguments).arguments.map ArgumentDecision.action = [actionResolve, actionResolve, actionSkip] := by
  native_decide

def malformedVarianceArgument : ArgumentInput := { variance := 3, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 50, rangeEnd := 53 }

theorem malformed_variance_prefix_is_rejected_instance :
    (decideArgument malformedVarianceArgument).action = actionInvalid := by
  native_decide

def malformedArguments : Input := { constructorKind := 0, aliasParameterCount := 0, nominalParameterCount := 3, lessThanStart := 30, lessThanEnd := 31, arguments := [
  { variance := 0, bodyState := 0, singleStar := false, hasRange := false, rangeStart := 0, rangeEnd := 0 },
  { variance := 0, bodyState := 1, singleStar := false, hasRange := true, rangeStart := 32, rangeEnd := 38 },
  { variance := 2, bodyState := 3, singleStar := false, hasRange := true, rangeStart := 40, rangeEnd := 47 }] }

theorem empty_failed_and_partial_arguments_report_in_source_order_instance :
    (plan malformedArguments).arguments = [
      { action := actionInvalid, hasRange := false, rangeStart := 0, rangeEnd := 0 },
      { action := actionInvalid, hasRange := true, rangeStart := 32, rangeEnd := 38 },
      { action := actionInvalid, hasRange := true, rangeStart := 40, rangeEnd := 47 }] := by
  native_decide

end ParserProofs.AnnotationTypeArgumentPlan

namespace ParserProofs.AnnotationUseSiteTarget

inductive Category where
  | classLike
  | function
  | property
  | typeAlias
  | enumEntry

inductive Target where
  | property
  | field
  | delegate
  | get
  | set
  | receiver
  | unsupported

inductive Site where
  | property
  | field
  | delegate
  | getter
  | setter
  | extensionReceiver

def resolve : Category → Target → Option Site
  | .property, .property => some .property
  | .property, .field => some .field
  | .property, .delegate => some .delegate
  | .property, .get => some .getter
  | .property, .set => some .setter
  | .function, .receiver => some .extensionReceiver
  | _, _ => none

/-- Declaration-level routing. Storage, receiver presence and @Target checks use Sema data. -/
inductive AppliesTo : Category → Target → Site → Prop where
  | property : AppliesTo .property .property .property
  | field : AppliesTo .property .field .field
  | delegate : AppliesTo .property .delegate .delegate
  | getter : AppliesTo .property .get .getter
  | setter : AppliesTo .property .set .setter
  | receiver : AppliesTo .function .receiver .extensionReceiver

theorem resolves_iff_applies (category : Category) (target : Target) (site : Site) :
    resolve category target = some site ↔ AppliesTo category target site := by
  constructor
  · intro resolved
    cases category <;> cases target <;> simp [resolve] at resolved <;> subst site <;> constructor
  · intro applies
    cases applies <;> rfl

theorem rejects_iff_no_site (category : Category) (target : Target) :
    resolve category target = none ↔ ¬ ∃ site, AppliesTo category target site := by
  constructor
  · intro rejected ⟨site, applies⟩
    have resolved := (resolves_iff_applies category target site).mpr applies
    simp [rejected] at resolved
  · intro noSite
    cases resolved : resolve category target with
    | none => rfl
    | some site => exact (noSite ⟨site, (resolves_iff_applies category target site).mp resolved⟩).elim

end ParserProofs.AnnotationUseSiteTarget
