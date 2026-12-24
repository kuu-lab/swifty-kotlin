import Std.Data.HashSet.Basic

set_option warningAsError true


namespace ParserProofs.HiltViewModel

/-- Binary owners and descriptors of the AndroidX Hilt navigation-compose ABI.
    The keyed shape is the post-1.1 public shape. It is classified so an
    incomplete or newer facade is rejected explicitly instead of being treated
    as the legacy owner-only ABI. -/
def hiltFacadeOwner := "androidx/hilt/navigation/compose/HiltViewModelKt"
def viewModelFacadeOwner := "androidx/lifecycle/viewmodel/compose/ViewModelKt"
def localOwnerOwner := "androidx/lifecycle/viewmodel/compose/LocalViewModelStoreOwner"

def hiltViewModelName := "hiltViewModel"
def createFactoryName := "createHiltViewModelFactory"
def getCurrentName := "getCurrent"
def viewModelName := "viewModel"

def storeOwnerType := "Landroidx/lifecycle/ViewModelStoreOwner;"
def composerType := "Landroidx/compose/runtime/Composer;"
def factoryType := "Landroidx/lifecycle/ViewModelProvider$Factory;"
def modelType := "Landroidx/lifecycle/ViewModel;"
def extrasType := "Landroidx/lifecycle/viewmodel/CreationExtras;"
def stringType := "Ljava/lang/String;"
def classType := "Ljava/lang/Class;"

def legacyReifiedDescriptor :=
  "(" ++ storeOwnerType ++ composerType ++ "II)" ++ modelType

def keyedReifiedDescriptor :=
  "(" ++ storeOwnerType ++ stringType ++ composerType ++ "II)" ++ modelType

def localOwnerDescriptor :=
  "(" ++ composerType ++ "I)" ++ storeOwnerType

def factoryDescriptor :=
  "(" ++ storeOwnerType ++ composerType ++ "I)" ++ factoryType

def viewModelDescriptor :=
  "(" ++ classType ++ storeOwnerType ++ stringType ++ factoryType ++ extrasType ++ composerType ++ "II)" ++ modelType

inductive Version where
  | none
  | legacy
  | keyed
  deriving Repr, DecidableEq

inductive FacadeStatus where
  | missing
  | nonKotlin
  | kotlinNonFile
  | kotlinFile
  deriving Repr, DecidableEq

inductive Rejection where
  | none
  | noComposeRuntime
  | incompleteFacade
  | reifiedWrongStaticness
  | reifiedInaccessible
  | unsupportedKeyedVersion
  | missingReified
  | missingOwnerAccessor
  | missingFactory
  | missingViewModel
  deriving Repr, DecidableEq

structure MethodRow where
  name : String
  descriptor : String
  isStatic : Bool
  isProtected : Bool
  isPackagePrivate : Bool
  deriving Repr, DecidableEq

structure ClassInput where
  present : Bool
  status : FacadeStatus
  owner : String
  methods : List MethodRow
  deriving Repr

structure ClasspathFacts where
  hasComposeRuntime : Bool
  hiltFacade : ClassInput
  localOwner : ClassInput
  viewModelFacade : ClassInput
  deriving Repr

/-- The visibility predicate mirrors the production classpath lookup: rows
    have already gone through classfile inclusion filtering, and the feature
    lookup itself rejects only protected members. Package-private rows are
    retained as an observation bit so malformed fixtures remain visible in
    diagnostics. -/
def accessible (method : MethodRow) : Bool :=
  !method.isProtected

def compatibleMethod (name descriptor : String) (static : Bool) (method : MethodRow) : Bool :=
  method.name == name &&
  method.descriptor == descriptor &&
  method.isStatic == static &&
  accessible method

def firstMatch (methods : List MethodRow) (name descriptor : String) (static : Bool) : Option Nat :=
  match methods with
  | [] => none
  | method :: rest =>
    if compatibleMethod name descriptor static method then
      some 0
    else
      (firstMatch rest name descriptor static).map (· + 1)

def anyMethod (methods : List MethodRow) (predicate : MethodRow → Bool) : Bool :=
  methods.any predicate

def exactReifiedShape (method : MethodRow) : Bool :=
  method.name == hiltViewModelName && method.descriptor == legacyReifiedDescriptor

def keyedReifiedShape (method : MethodRow) : Bool :=
  method.name == hiltViewModelName && method.descriptor == keyedReifiedDescriptor

def reifiedWrongStaticness (methods : List MethodRow) : Bool :=
  anyMethod methods fun method => exactReifiedShape method && method.isStatic != true

def reifiedInaccessible (methods : List MethodRow) : Bool :=
  anyMethod methods fun method => exactReifiedShape method && !accessible method

def keyedReifiedPresent (methods : List MethodRow) : Bool :=
  anyMethod methods keyedReifiedShape

def otherReifiedDescriptorPresent (methods : List MethodRow) : Bool :=
  anyMethod methods fun method =>
    method.name == hiltViewModelName &&
    method.descriptor != legacyReifiedDescriptor &&
    method.descriptor != keyedReifiedDescriptor

def packagePrivateCompatibleShapePresent (methods : List MethodRow) : Bool :=
  anyMethod methods fun method => exactReifiedShape method && method.isPackagePrivate

def observationBits (methods : List MethodRow) : Nat :=
  (if reifiedWrongStaticness methods then 1 else 0) +
  (if reifiedInaccessible methods then 2 else 0) +
  (if keyedReifiedPresent methods then 4 else 0) +
  (if otherReifiedDescriptorPresent methods then 8 else 0) +
  (if packagePrivateCompatibleShapePresent methods then 16 else 0)

def ownerMatches (expected : String) (input : ClassInput) : Bool :=
  input.present && input.owner == expected

structure Selection where
  compatible : Bool
  version : Version
  rejection : Rejection
  reifiedIndex : Option Nat
  ownerIndex : Option Nat
  factoryIndex : Option Nat
  modelIndex : Option Nat
  observations : Nat
  deriving Repr

def incomplete (rejection : Rejection) (observations : Nat) : Selection :=
  ⟨false, .none, rejection, none, none, none, none, observations⟩

def selectReified (methods : List MethodRow) : Option Nat × Version × Rejection :=
  match firstMatch methods hiltViewModelName legacyReifiedDescriptor true with
  | some index => (some index, .legacy, .none)
  | none =>
    if reifiedWrongStaticness methods then (none, .none, .reifiedWrongStaticness)
    else if reifiedInaccessible methods then (none, .none, .reifiedInaccessible)
    else if keyedReifiedPresent methods then (none, .keyed, .unsupportedKeyedVersion)
    else (none, .none, .missingReified)

/-- Select the four classpath entry points in the same order as production.
    A facade missing Kotlin file-facade metadata, a wrong owner, a wrong
    descriptor, an inaccessible row, or a static/instance mismatch is not a
    compatible ABI. -/
def selectClasspath (facts : ClasspathFacts) : Selection :=
  let observations := observationBits facts.hiltFacade.methods
  if !facts.hasComposeRuntime then
    incomplete .noComposeRuntime observations
  else if facts.hiltFacade.status != .kotlinFile || !ownerMatches hiltFacadeOwner facts.hiltFacade then
    incomplete .incompleteFacade observations
  else
    let (reified, version, reifiedRejection) := selectReified facts.hiltFacade.methods
    match reified with
    | none => ⟨false, version, reifiedRejection, none, none, none, none, observations⟩
    | some reifiedIndex =>
      match firstMatch facts.localOwner.methods getCurrentName localOwnerDescriptor false with
      | none => ⟨false, version, .missingOwnerAccessor, some reifiedIndex, none, none, none, observations⟩
      | some ownerIndex =>
        if !ownerMatches localOwnerOwner facts.localOwner then
          ⟨false, version, .missingOwnerAccessor, some reifiedIndex, none, none, none, observations⟩
        else
          match firstMatch facts.hiltFacade.methods createFactoryName factoryDescriptor true with
          | none => ⟨false, version, .missingFactory, some reifiedIndex, some ownerIndex, none, none, observations⟩
          | some factoryIndex =>
            match firstMatch facts.viewModelFacade.methods viewModelName viewModelDescriptor true with
            | none => ⟨false, version, .missingViewModel, some reifiedIndex, some ownerIndex, some factoryIndex, none, observations⟩
            | some modelIndex =>
              if !ownerMatches viewModelFacadeOwner facts.viewModelFacade then
                ⟨false, version, .missingViewModel, some reifiedIndex, some ownerIndex, some factoryIndex, none, observations⟩
              else
                ⟨true, version, .none, some reifiedIndex, some ownerIndex, some factoryIndex, some modelIndex, observations⟩

def classifyReified (owner name descriptor : String) : Version :=
  if owner == hiltFacadeOwner && name == hiltViewModelName && descriptor == legacyReifiedDescriptor then
    .legacy
  else if owner == hiltFacadeOwner && name == hiltViewModelName && descriptor == keyedReifiedDescriptor then
    .keyed
  else
    .none

theorem classify_reified_has_one_version (owner name descriptor : String) :
    classifyReified owner name descriptor = .legacy →
    classifyReified owner name descriptor ≠ .keyed := by
  intro legacy keyed
  rw [legacy] at keyed
  contradiction

inductive OwnerSource where
  | none
  | explicit
  | local
  deriving Repr, DecidableEq

inductive CallError where
  | none
  | missingComposerOrType
  | invalidDefaultMask
  deriving Repr, DecidableEq

structure CallFacts where
  hasExplicitOwner : Bool
  hasComposer : Bool
  hasReifiedType : Bool
  parameterCount : Nat
  defaultIndex : Nat
  maskBitWidth : Nat
  deriving Repr, DecidableEq

structure CallPlan where
  error : CallError
  ownerSource : OwnerSource
  useLocalNullCheck : Bool
  keyIsNull : Bool
  extrasAreNull : Bool
  defaultMask : Nat
  defaultMaskWord : Nat
  deriving Repr, DecidableEq

/-- The Hilt lowering emits exactly one JVM Int default-mask word. It is
    valid only when the defaulted parameter exists and the whole logical
    parameter list fits in that mask word. -/
def defaultMaskPlan (parameterCount defaultIndex maskBitWidth : Nat) : Option Nat :=
  if defaultIndex < parameterCount && parameterCount ≤ maskBitWidth && maskBitWidth ≤ 32 && maskBitWidth ≠ 0 then
    some (2 ^ defaultIndex)
  else
    none

def planCall (facts : CallFacts) : CallPlan :=
  if !facts.hasComposer || !facts.hasReifiedType then
    ⟨.missingComposerOrType, .none, false, false, false, 0, 0⟩
  else
    match defaultMaskPlan facts.parameterCount facts.defaultIndex facts.maskBitWidth with
    | none => ⟨.invalidDefaultMask, .none, false, false, false, 0, 0⟩
    | some mask =>
      if facts.hasExplicitOwner then
        ⟨.none, .explicit, false, true, true, mask, facts.defaultIndex / facts.maskBitWidth⟩
      else
        ⟨.none, .local, true, true, true, mask, facts.defaultIndex / facts.maskBitWidth⟩

theorem default_mask_plan_boundary (parameterCount defaultIndex maskBitWidth mask : Nat)
    (h : defaultMaskPlan parameterCount defaultIndex maskBitWidth = some mask) :
    defaultIndex < parameterCount ∧
      parameterCount ≤ maskBitWidth ∧
      maskBitWidth ≤ 32 ∧
      mask = 2 ^ defaultIndex := by
  unfold defaultMaskPlan at h
  split at h
  · rename_i valid
    simp at valid
    injection h with maskEq
    refine ⟨?_, ?_, ?_, maskEq.symm⟩ <;> omega
  · contradiction

theorem default_mask_stays_in_first_word (parameterCount defaultIndex maskBitWidth mask : Nat)
    (h : defaultMaskPlan parameterCount defaultIndex maskBitWidth = some mask) :
    defaultIndex / maskBitWidth = 0 := by
  have boundary := default_mask_plan_boundary parameterCount defaultIndex maskBitWidth mask h
  have index_lt_width : defaultIndex < maskBitWidth := by omega
  exact Nat.div_eq_of_lt index_lt_width

theorem explicit_owner_plan (parameterCount defaultIndex maskBitWidth mask : Nat)
    (hMask : defaultMaskPlan parameterCount defaultIndex maskBitWidth = some mask) :
    planCall ⟨true, true, true, parameterCount, defaultIndex, maskBitWidth⟩ =
      ⟨.none, .explicit, false, true, true, mask, 0⟩ := by
  have hWord := default_mask_stays_in_first_word parameterCount defaultIndex maskBitWidth mask hMask
  simp [planCall, hMask, hWord]

theorem local_owner_plan (parameterCount defaultIndex maskBitWidth mask : Nat)
    (hMask : defaultMaskPlan parameterCount defaultIndex maskBitWidth = some mask) :
    planCall ⟨false, true, true, parameterCount, defaultIndex, maskBitWidth⟩ =
      ⟨.none, .local, true, true, true, mask, 0⟩ := by
  have hWord := default_mask_stays_in_first_word parameterCount defaultIndex maskBitWidth mask hMask
  simp [planCall, hMask, hWord]

theorem invalid_default_mask_rejects
    (hasExplicitOwner : Bool) (parameterCount defaultIndex maskBitWidth : Nat)
    (hInvalid :
      parameterCount ≤ defaultIndex ∨
      maskBitWidth < parameterCount ∨
      32 < maskBitWidth ∨
      maskBitWidth = 0) :
    planCall ⟨hasExplicitOwner, true, true, parameterCount, defaultIndex, maskBitWidth⟩ =
      ⟨.invalidDefaultMask, .none, false, false, false, 0, 0⟩ := by
  have hNone : defaultMaskPlan parameterCount defaultIndex maskBitWidth = none := by
    unfold defaultMaskPlan
    split
    · rename_i hValid
      simp only [Bool.and_eq_true, decide_eq_true_eq] at hValid
      omega
    · rfl
  simp [planCall, hNone]

theorem compatible_classpath_when_all_guards_hold
    (facts : ClasspathFacts) (reifiedIdx ownerIdx factoryIdx modelIdx : Nat)
    (version : Version) (rej : Rejection)
    (hCompose : facts.hasComposeRuntime = true)
    (hFacadeStatus : facts.hiltFacade.status = .kotlinFile)
    (hFacadeOwner : ownerMatches hiltFacadeOwner facts.hiltFacade = true)
    (hReified : selectReified facts.hiltFacade.methods = (some reifiedIdx, version, rej))
    (hOwnerMatch : firstMatch facts.localOwner.methods getCurrentName localOwnerDescriptor false = some ownerIdx)
    (hLocalOwner : ownerMatches localOwnerOwner facts.localOwner = true)
    (hFactory : firstMatch facts.hiltFacade.methods createFactoryName factoryDescriptor true = some factoryIdx)
    (hModel : firstMatch facts.viewModelFacade.methods viewModelName viewModelDescriptor true = some modelIdx)
    (hVmOwner : ownerMatches viewModelFacadeOwner facts.viewModelFacade = true) :
    (selectClasspath facts).compatible = true := by
  simp [selectClasspath, hCompose, hFacadeStatus, hFacadeOwner, hReified,
    hOwnerMatch, hLocalOwner, hFactory, hModel, hVmOwner]

theorem keyed_reified_is_rejected
    (facts : ClasspathFacts) (version : Version)
    (hCompose : facts.hasComposeRuntime = true)
    (hFacadeStatus : facts.hiltFacade.status = .kotlinFile)
    (hFacadeOwner : ownerMatches hiltFacadeOwner facts.hiltFacade = true)
    (hKeyed : selectReified facts.hiltFacade.methods = (none, version, .unsupportedKeyedVersion)) :
    (selectClasspath facts).compatible = false ∧
      (selectClasspath facts).rejection = .unsupportedKeyedVersion := by
  simp [selectClasspath, hCompose, hFacadeStatus, hFacadeOwner, hKeyed]

end ParserProofs.HiltViewModel


namespace ParserProofs.MetroEntrySelection

structure MethodInput where
  id : Nat
  key : String
  isAbstract : Bool
  isSuspend : Bool
  parameterCount : Nat
  isUnit : Bool
  deriving Repr, BEq, DecidableEq

structure OwnerInput where
  interfaces : List Nat
  methods : List MethodInput
  deriving Repr, BEq, DecidableEq

structure Entry where
  key : String
  method : MethodInput
  deriving Repr, BEq, DecidableEq

def totalEdges (owners : List OwnerInput) : Nat :=
  owners.foldl (fun acc owner => acc + owner.interfaces.length) 0

def addEntry (entries : List Entry) (method : MethodInput) : List Entry :=
  if entries.any (fun entry => entry.key == method.key) then entries else entries ++ [⟨method.key, method⟩]

def visitMethods (entries : List Entry) (methods : List MethodInput) : List Entry :=
  methods.foldl addEntry entries

private structure SearchState where
  visited : Std.HashSet Nat
  entryKeys : Std.HashSet String
  entries : Array Entry

private def visitMethodsFast (state : SearchState) (methods : List MethodInput) : SearchState := Id.run do
  let mut result := state
  for methodInput in methods do
    if !result.entryKeys.contains methodInput.key then
      result := {
        visited := result.visited
        entryKeys := result.entryKeys.insert methodInput.key
        entries := result.entries.push ⟨methodInput.key, methodInput⟩
      }
  return result

private def searchLoopFast (owners : Array OwnerInput) (pending : List Nat) (state : SearchState) :
    Nat → SearchState
  | 0 => state
  | fuel + 1 =>
    match pending with
    | [] => state
    | ownerIndex :: rest =>
      if state.visited.contains ownerIndex then
        searchLoopFast owners rest state fuel
      else
        let visitedState := { state with visited := state.visited.insert ownerIndex }
        match owners[ownerIndex]? with
        | none => searchLoopFast owners rest visitedState fuel
        | some owner =>
          searchLoopFast owners (owner.interfaces ++ rest) (visitMethodsFast visitedState owner.methods) fuel

def searchEntries (owners : List OwnerInput) : List Entry :=
  let state : SearchState := ⟨{}, {}, #[]⟩
  (searchLoopFast owners.toArray [0] state (owners.length + totalEdges owners + 1)).entries.toList

def sortedAbstractEntries (owners : List OwnerInput) : List Entry :=
  (searchEntries owners).filter (fun entry => entry.method.isAbstract)
    |>.mergeSort (fun left right => left.key <= right.key)

def invalidEntry (entry : Entry) : Bool :=
  entry.method.isSuspend || entry.method.parameterCount != 0 || entry.method.isUnit

def firstInvalid (owners : List OwnerInput) : Option MethodInput :=
  (sortedAbstractEntries owners).find? invalidEntry |>.map Entry.method

def selectEntries (owners : List OwnerInput) : List MethodInput :=
  if firstInvalid owners |>.isSome then [] else (sortedAbstractEntries owners).map Entry.method

def method (id : Nat) (key : String) (isAbstract isSuspend : Bool) (parameterCount : Nat) (isUnit : Bool) : MethodInput :=
  ⟨id, key, isAbstract, isSuspend, parameterCount, isUnit⟩

def owner (interfaces : List Nat) (methods : List MethodInput) : OwnerInput :=
  ⟨interfaces, methods⟩

theorem addEntry_first_declaration_wins (entries : List Entry) (m : MethodInput)
    (hPresent : entries.any (fun entry => entry.key == m.key) = true) :
    addEntry entries m = entries := by
  simp [addEntry, hPresent]

theorem addEntry_appends_fresh_key (entries : List Entry) (m : MethodInput)
    (hAbsent : entries.any (fun entry => entry.key == m.key) = false) :
    addEntry entries m = entries ++ [⟨m.key, m⟩] := by
  simp [addEntry, hAbsent]

theorem sortedAbstractEntries_all_abstract (owners : List OwnerInput) (entry : Entry)
    (hMem : entry ∈ sortedAbstractEntries owners) :
    entry.method.isAbstract = true := by
  unfold sortedAbstractEntries at hMem
  have hFilt : entry ∈ (searchEntries owners).filter (fun e => e.method.isAbstract) :=
    (List.mem_mergeSort.mp hMem)
  exact (List.mem_filter.mp hFilt).2

theorem invalidEntry_iff (entry : Entry) :
    invalidEntry entry = true ↔
      entry.method.isSuspend = true ∨
      entry.method.parameterCount ≠ 0 ∨
      entry.method.isUnit = true := by
  simp [invalidEntry, Bool.or_eq_true, or_assoc]

theorem selectEntries_empty_when_invalid_present (owners : List OwnerInput) (m : MethodInput)
    (hInv : firstInvalid owners = some m) :
    selectEntries owners = [] := by
  simp [selectEntries, hInv]

theorem selectEntries_returns_sorted_abstract_when_all_valid (owners : List OwnerInput)
    (hValid : firstInvalid owners = none) :
    selectEntries owners = (sortedAbstractEntries owners).map Entry.method := by
  simp [selectEntries, hValid]

end ParserProofs.MetroEntrySelection


namespace ParserProofs.MetroQualifierKey

def commaByte : UInt8 := 0x2C
def equalsByte : UInt8 := 0x3D
def minusByte : UInt8 := 0x2D
def zeroByte : UInt8 := 0x30

def digitByte (digit : Nat) : UInt8 :=
  UInt8.ofNat (0x30 + digit)

def decimalDigits (value : Nat) : List UInt8 :=
  (toString value).toUTF8.data.toList

def ascii (byte : UInt8) : List UInt8 := [byte]

def signedDecimal (bits : Nat) (value : Nat) : List UInt8 :=
  let signBit := 2 ^ (bits - 1)
  if value ≥ signBit then
    minusByte :: decimalDigits (2 ^ bits - value)
  else
    decimalDigits value

mutual
  inductive QValue where
    | string (bytes : List UInt8)
    | int (bits : Nat)
    | long (bits : Nat)
    | float (bits : Nat)
    | double (bits : Nat)
    | boolean (value : Bool)
    | null
    | integral (bits : Nat) (tag : UInt8)
    | classType (bytes : List UInt8)
    | enumEntry (owner entry : List UInt8)
    | array (elements : List QValue)
    | annotation (descriptor : List UInt8) (elements : List QElement)
    deriving Repr

  inductive QElement where
    | mk (name : List UInt8) (value : QValue)
    deriving Repr
end

def elementName : QElement → List UInt8
  | .mk name _ => name

def readBE32Bytes (b0 b1 b2 b3 : UInt8) : Nat :=
  b0.toNat * 16777216 + b1.toNat * 65536 + b2.toNat * 256 + b3.toNat

def readBE32 : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: rest => some (readBE32Bytes b0 b1 b2 b3, rest)
  | _ => none

def readBE64 : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: b4 :: b5 :: b6 :: b7 :: rest =>
      let high := readBE32Bytes b0 b1 b2 b3
      let low := readBE32Bytes b4 b5 b6 b7
      some (high * 4294967296 + low, rest)
  | _ => none

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) := do
  let (count, rest) ← readBE32 bytes
  if rest.length < count then
    none
  else
    some (rest.take count, rest.drop count)

mutual
  def parseValueFuel : Nat → List UInt8 → Option (QValue × List UInt8)
    | 0, _ => none
    | fuel + 1, bytes => do
      let kind :: rest := bytes | none
      match kind.toNat with
      | 0 =>
        let (text, tail) ← readBytes rest
        some (.string text, tail)
      | 1 =>
        let (bits, tail) ← readBE32 rest
        some (.int bits, tail)
      | 2 =>
        let (bits, tail) ← readBE64 rest
        some (.long bits, tail)
      | 3 =>
        let (bits, tail) ← readBE32 rest
        some (.float bits, tail)
      | 4 =>
        let (bits, tail) ← readBE64 rest
        some (.double bits, tail)
      | 5 =>
        let value :: tail := rest | none
        some (.boolean (value != 0), tail)
      | 6 => some (.null, rest)
      | 7 =>
        let tag :: afterTag := rest | none
        let (bits, tail) ← readBE32 afterTag
        some (.integral bits tag, tail)
      | 8 =>
        let (name, tail) ← readBytes rest
        some (.classType name, tail)
      | 9 =>
        let (owner, afterOwner) ← readBytes rest
        let (entry, tail) ← readBytes afterOwner
        some (.enumEntry owner entry, tail)
      | 10 => do
        let (count, afterCount) ← readBE32 rest
        let (elements, tail) ← parseValuesFuel fuel count afterCount []
        some (.array elements, tail)
      | 11 => do
        let (descriptor, elements, tail) ← parseAnnotationFuel fuel rest
        some (.annotation descriptor elements, tail)
      | _ => none

  def parseValuesFuel : Nat → Nat → List UInt8 → List QValue → Option (List QValue × List UInt8)
    | _, 0, bytes, acc => some (acc.reverse, bytes)
    | 0, _ + 1, _, _ => none
    | fuel + 1, count + 1, bytes, acc => do
      let (value, rest) ← parseValueFuel fuel bytes
      parseValuesFuel fuel count rest (value :: acc)

  def parseElementsFuel : Nat → Nat → List UInt8 → List QElement → Option (List QElement × List UInt8)
    | _, 0, bytes, acc => some (acc.reverse, bytes)
    | 0, _ + 1, _, _ => none
    | fuel + 1, count + 1, bytes, acc => do
      let (name, afterName) ← readBytes bytes
      let (value, rest) ← parseValueFuel fuel afterName
      parseElementsFuel fuel count rest (.mk name value :: acc)

  def parseAnnotationFuel : Nat → List UInt8 → Option (List UInt8 × List QElement × List UInt8)
    | 0, _ => none
    | fuel + 1, bytes => do
      let (descriptor, afterDescriptor) ← readBytes bytes
      let (count, afterCount) ← readBE32 afterDescriptor
      let (elements, tail) ← parseElementsFuel fuel count afterCount []
      some (descriptor, elements, tail)
end

def parseAnnotation (bytes : List UInt8) : Option (List UInt8 × List QElement × List UInt8) :=
  parseAnnotationFuel (2 * bytes.length + 2) bytes

def byteListLess : List UInt8 → List UInt8 → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | x :: xs, y :: ys =>
    if x == y then byteListLess xs ys else x < y

def insertElement (element : QElement) : List QElement → List QElement
  | [] => [element]
  | x :: rest =>
    if byteListLess (elementName element) (elementName x) then
      element :: x :: rest
    else
      x :: insertElement element rest

def sortElements : List QElement → List QElement
  | [] => []
  | x :: rest => insertElement x (sortElements rest)

def replaceOrAppendElement (element : QElement) : List QElement → List QElement
  | [] => [element]
  | x :: rest =>
    if elementName x == elementName element then
      element :: rest
    else
      x :: replaceOrAppendElement element rest

def mergeElements : List QElement → List QElement → List QElement
  | [], acc => acc
  | x :: rest, acc => mergeElements rest (replaceOrAppendElement x acc)

def intercalateComma : List (List UInt8) → List UInt8
  | [] => []
  | [x] => x
  | x :: y :: rest => x ++ commaByte :: intercalateComma (y :: rest)

private def insertEncodedPair (pair : List UInt8 × List UInt8) :
    List (List UInt8 × List UInt8) → List (List UInt8 × List UInt8)
  | [] => [pair]
  | x :: rest =>
    if byteListLess pair.1 x.1 then
      pair :: x :: rest
    else
      x :: insertEncodedPair pair rest

private def sortEncodedPairs : List (List UInt8 × List UInt8) → List (List UInt8 × List UInt8)
  | [] => []
  | x :: rest => insertEncodedPair x (sortEncodedPairs rest)

private def replaceOrAppendEncodedPair (pair : List UInt8 × List UInt8) :
    List (List UInt8 × List UInt8) → List (List UInt8 × List UInt8)
  | [] => [pair]
  | x :: rest =>
    if x.1 == pair.1 then
      pair :: rest
    else
      x :: replaceOrAppendEncodedPair pair rest

private def mergeEncodedPairs :
    List (List UInt8 × List UInt8) → List (List UInt8 × List UInt8) → List (List UInt8 × List UInt8)
  | [], acc => acc
  | x :: rest, acc => mergeEncodedPairs rest (replaceOrAppendEncodedPair x acc)

mutual
  def encodeArrayValues : List QValue → List (List UInt8)
    | [] => []
    | x :: rest => encodeValue x :: encodeArrayValues rest

  def encodeValue : QValue → List UInt8
    | .string text => ascii 0x73 ++ decimalDigits text.length ++ ascii 0x3A ++ text
    | .int bits => ascii 0x49 ++ signedDecimal 32 bits
    | .long bits => ascii 0x4A ++ signedDecimal 64 bits
    | .float bits => ascii 0x46 ++ decimalDigits bits
    | .double bits => ascii 0x44 ++ decimalDigits bits
    | .boolean true => [0x5A, 0x31]
    | .boolean false => [0x5A, 0x30]
    | .null => [0x4E]
    | .integral bits tag => decimalDigits tag.toNat ++ ascii 0x3A ++ signedDecimal 32 bits
    | .classType name => name
    | .enumEntry owner entry => owner ++ ascii 0x2E ++ entry
    | .array elements => ascii 0x5B ++ intercalateComma (encodeArrayValues elements) ++ ascii 0x5D
    | .annotation descriptor elements =>
      descriptor ++ intercalateComma
        ((sortEncodedPairs (mergeEncodedPairs (encodeElementPairs elements) [])).map fun (name, encoded) =>
          name ++ ascii equalsByte ++ encoded)

  def encodeElementPairs : List QElement → List (List UInt8 × List UInt8)
    | [] => []
    | .mk name value :: rest => (name, encodeValue value) :: encodeElementPairs rest
end

def encodeAnnotation (descriptor : List UInt8) (elements : List QElement) : List UInt8 :=
  encodeValue (.annotation descriptor elements)

private def utf8Bytes (text : String) : List UInt8 := text.toUTF8.toList

/-- Canonicalize a serialized qualifier annotation. Input elements are already
    in default-then-explicit order; replacement of a duplicate key here is what
    makes an explicit value override the default before deterministic sorting. -/
def canonicalQualifierKey (bytes : List UInt8) : Option (List UInt8) := do
  let (descriptor, elements, tail) ← parseAnnotation bytes
  if tail.isEmpty then
    some (encodeAnnotation descriptor elements)
  else
    none

theorem replaceOrAppendElement_overrides_matching_key
    (pre post : List QElement) (oldElem newElem : QElement)
    (hPre : ∀ x ∈ pre, elementName x ≠ elementName newElem)
    (hMatch : elementName oldElem = elementName newElem) :
    replaceOrAppendElement newElem (pre ++ oldElem :: post) = pre ++ newElem :: post := by
  induction pre with
  | nil =>
    simp [replaceOrAppendElement, hMatch]
  | cons head tail ih =>
    have hHead : elementName head ≠ elementName newElem := hPre head (by simp)
    have hTail : ∀ x ∈ tail, elementName x ≠ elementName newElem := fun x hx => hPre x (by simp [hx])
    simp [replaceOrAppendElement, hHead, ih hTail]

private theorem insertElement_length (element : QElement) (elements : List QElement) :
    (insertElement element elements).length = elements.length + 1 := by
  induction elements with
  | nil => rfl
  | cons x rest ih =>
    unfold insertElement
    split <;> simp [ih]

theorem sortElements_length (elements : List QElement) :
    (sortElements elements).length = elements.length := by
  induction elements with
  | nil => rfl
  | cons x rest ih =>
    simp [sortElements, insertElement_length, ih]

theorem canonicalQualifierKey_rejects_trailing_bytes
    (bytes desc tail : List UInt8) (elems : List QElement)
    (hParse : parseAnnotation bytes = some (desc, elems, tail))
    (hNonEmpty : tail ≠ []) :
    canonicalQualifierKey bytes = none := by
  unfold canonicalQualifierKey
  cases tail with
  | nil => exact absurd rfl hNonEmpty
  | cons _ _ => simp [hParse]

end ParserProofs.MetroQualifierKey


namespace ParserProofs.GlanceActivityAction

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def glanceFacadeBytes : List UInt8 := asciiBytes "androidx/glance/action/StartActivityActionKt"
def actionNameBytes : List UInt8 := asciiBytes "actionStartActivity"
def defaultNameBytes : List UInt8 := asciiBytes "actionStartActivity$default"
def reifiedDescriptorBytes : List UInt8 :=
  asciiBytes "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
def ordinaryDescriptorBytes : List UInt8 :=
  asciiBytes "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
def defaultDescriptorBytes : List UInt8 :=
  asciiBytes "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;ILjava/lang/Object;)Landroidx/glance/action/Action;"

structure MethodFacts where
  owner : List UInt8
  name : List UInt8
  descriptor : List UInt8
  isStatic : Bool
  deriving Repr, DecidableEq

structure DefaultMethodFacts where
  name : List UInt8
  descriptor : List UInt8
  deriving Repr, DecidableEq

def isReifiedMethod (method : MethodFacts) : Bool :=
  method.owner == glanceFacadeBytes &&
    method.isStatic &&
    method.name == actionNameBytes &&
    method.descriptor == reifiedDescriptorBytes

def isOrdinaryMethod (method : MethodFacts) : Bool :=
  method.isStatic &&
    method.name == actionNameBytes &&
    method.descriptor == ordinaryDescriptorBytes

def isDefaultMethod (method : DefaultMethodFacts) : Bool :=
  method.name == defaultNameBytes &&
    method.descriptor == defaultDescriptorBytes

def firstIndexWhere (predicate : α → Bool) : List α → Nat → Option Nat
  | [], _ => none
  | value :: rest, index =>
      if predicate value then some index else firstIndexWhere predicate rest (index + 1)

structure TargetScan where
  reifiedIndex : Option Nat
  ordinaryIndex : Option Nat
  defaultIndex : Option Nat
  deriving Repr, DecidableEq

def scanTarget (ordinary : List MethodFacts) (defaults : List DefaultMethodFacts) : TargetScan :=
  { reifiedIndex := firstIndexWhere isReifiedMethod ordinary 0
    ordinaryIndex := firstIndexWhere isOrdinaryMethod ordinary 0
    defaultIndex := firstIndexWhere isDefaultMethod defaults 0 }

structure TargetSelection where
  reifiedIndex : Nat
  ordinaryIndex : Nat
  defaultIndex : Nat
  deriving Repr, DecidableEq

def completeTarget (scan : TargetScan) : Option TargetSelection :=
  match scan.reifiedIndex, scan.ordinaryIndex, scan.defaultIndex with
  | some reifiedIndex, some ordinaryIndex, some defaultIndex =>
      some { reifiedIndex, ordinaryIndex, defaultIndex }
  | _, _, _ => none

inductive ActivityCallRoute where
  | none
  | ordinary
  | default
  deriving Repr, DecidableEq

inductive ActivityArgumentSlot where
  | activity
  | explicitParameters
  | zeroParameters
  | defaultMask
  | zeroMarker
  deriving Repr, DecidableEq

structure ActivityCallPlan where
  requiresDiagnostic : Bool
  route : ActivityCallRoute
  arguments : List ActivityArgumentSlot
  mask : Nat
  deriving Repr, DecidableEq

def planActivityCall (hasTypeArgument isConcreteClass hasParametersArgument : Bool) : ActivityCallPlan :=
  if !hasTypeArgument || !isConcreteClass then
    { requiresDiagnostic := true, route := .none, arguments := [], mask := 0 }
  else if hasParametersArgument then
    { requiresDiagnostic := false, route := .ordinary,
      arguments := [.activity, .explicitParameters], mask := 0 }
  else
    { requiresDiagnostic := false, route := .default,
      arguments := [.activity, .zeroParameters, .defaultMask, .zeroMarker], mask := 2 }

theorem reified_method_requires_exact_signature (method : MethodFacts)
    (h : isReifiedMethod method = true) :
    method.owner = glanceFacadeBytes ∧ method.isStatic = true ∧
      method.name = actionNameBytes ∧ method.descriptor = reifiedDescriptorBytes := by
  simp [isReifiedMethod] at h
  exact ⟨h.1.1.1, h.1.1.2, h.1.2, h.2⟩

theorem ordinary_method_requires_exact_signature (method : MethodFacts)
    (h : isOrdinaryMethod method = true) :
    method.isStatic = true ∧ method.name = actionNameBytes ∧
      method.descriptor = ordinaryDescriptorBytes := by
  simp [isOrdinaryMethod] at h
  exact ⟨h.1.1, h.1.2, h.2⟩

theorem default_method_requires_exact_signature (method : DefaultMethodFacts)
    (h : isDefaultMethod method = true) :
    method.name = defaultNameBytes ∧ method.descriptor = defaultDescriptorBytes := by
  simp [isDefaultMethod] at h
  exact h

theorem complete_target_requires_every_entry (scan : TargetScan) (selection : TargetSelection)
    (h : completeTarget scan = some selection) :
    scan.reifiedIndex.isSome ∧ scan.ordinaryIndex.isSome ∧ scan.defaultIndex.isSome := by
  cases reified : scan.reifiedIndex <;> cases ordinary : scan.ordinaryIndex <;> cases default : scan.defaultIndex <;>
    simp [completeTarget, reified, ordinary, default] at h ⊢

theorem concrete_activity_is_required (hasTypeArgument isConcreteClass hasParametersArgument : Bool)
    (h : (planActivityCall hasTypeArgument isConcreteClass hasParametersArgument).requiresDiagnostic = false) :
    hasTypeArgument = true ∧ isConcreteClass = true := by
  cases hasTypeArgument <;> cases isConcreteClass <;> cases hasParametersArgument <;>
    simp [planActivityCall] at h ⊢

theorem explicit_parameters_use_the_ordinary_abi :
    planActivityCall true true true =
      { requiresDiagnostic := false, route := .ordinary,
        arguments := [.activity, .explicitParameters], mask := 0 } := rfl

theorem omitted_parameters_use_the_default_abi :
    planActivityCall true true false =
      { requiresDiagnostic := false, route := .default,
        arguments := [.activity, .zeroParameters, .defaultMask, .zeroMarker], mask := 2 } := rfl

theorem target_scan_prefers_the_first_matching_methods :
    scanTarget
      [
        ⟨asciiBytes "other/Owner", actionNameBytes, ordinaryDescriptorBytes, true⟩,
        ⟨glanceFacadeBytes, actionNameBytes, reifiedDescriptorBytes, true⟩,
        ⟨asciiBytes "other/Owner", actionNameBytes, ordinaryDescriptorBytes, true⟩
      ]
      [
        ⟨defaultNameBytes, asciiBytes "()V"⟩,
        ⟨defaultNameBytes, defaultDescriptorBytes⟩
      ] =
      { reifiedIndex := some 1, ordinaryIndex := some 0, defaultIndex := some 1 } := by
  decide

theorem missing_reified_method_does_not_complete_the_target :
    completeTarget (scanTarget
      [⟨glanceFacadeBytes, actionNameBytes, ordinaryDescriptorBytes, true⟩]
      [⟨defaultNameBytes, defaultDescriptorBytes⟩]) = none := by
  decide

theorem signature_mismatch_does_not_complete_the_target :
    completeTarget (scanTarget
      [
        ⟨glanceFacadeBytes, actionNameBytes, reifiedDescriptorBytes, true⟩,
        ⟨glanceFacadeBytes, actionNameBytes, reifiedDescriptorBytes, true⟩
      ]
      [⟨defaultNameBytes, defaultDescriptorBytes⟩]) = none := by
  decide

end ParserProofs.GlanceActivityAction

namespace ParserProofs.ComposeCallbackCarriers

private def functionPrefix := "Lkotlin/jvm/functions/Function"

private def loweredCarrier (logical : String) : Option String := do
  let suffix ← logical.dropPrefix? functionPrefix
  let digits ← suffix.dropSuffix? ";"
  if digits.utf8ByteSize > 2 then failure
  let arity ← digits.toNat?
  if arity + 2 > 22 || digits.toString != toString arity then failure
  return functionPrefix ++ toString (arity + 2) ++ ";"

def matchesParameter (physical logical : String) (callback : Bool) : Bool :=
  if callback then
    loweredCarrier logical == some physical
  else
    physical == if logical == "V" then "Lkotlin/Unit;" else logical

def matchesSignature (physical logical : Array String) (callbacks : Array Nat) (leading : Nat) : Bool :=
  physical.size == logical.size && !callbacks.isEmpty
    && callbacks.all (· < logical.size - leading)
    && (physical.zip logical).zipIdx.all fun ((actual, source), index) =>
      matchesParameter actual source (index >= leading && callbacks.contains (index - leading))

theorem unit_parameter_is_boxed (physical : String) :
    matchesParameter physical "V" false = (physical == "Lkotlin/Unit;") := rfl

theorem leading_parameter_matches_as_ordinary (physical logical : String)
    (callbacks : Array Nat) {index leading : Nat} (h : index < leading) :
    matchesParameter physical logical (index >= leading && callbacks.contains (index - leading))
      = matchesParameter physical logical false := by
  simp [Nat.not_le_of_lt h]

end ParserProofs.ComposeCallbackCarriers

namespace ParserProofs

def composeMaskPlan (paramCount : Nat) (hasDefault : Bool) (maskCount : Nat) : Option (Nat × Nat) :=
  let defaults := if hasDefault then (paramCount + 30) / 31 else 0
  if maskCount > defaults then some (maskCount - defaults, defaults) else none

theorem compose_plan_sums_to_masks (paramCount : Nat) (hasDefault : Bool) (maskCount changes defaults : Nat)
    (h : composeMaskPlan paramCount hasDefault maskCount = some (changes, defaults)) :
    changes + defaults = maskCount := by
  unfold composeMaskPlan at h
  split at h <;> simp_all <;> omega

theorem compose_plan_defaults_shape (paramCount : Nat) (hasDefault : Bool) (maskCount changes defaults : Nat)
    (h : composeMaskPlan paramCount hasDefault maskCount = some (changes, defaults)) :
    defaults = (if hasDefault then (paramCount + 30) / 31 else 0) := by
  unfold composeMaskPlan at h
  split at h <;> simp_all

theorem compose_plan_changes_positive (paramCount : Nat) (hasDefault : Bool) (maskCount changes defaults : Nat)
    (h : composeMaskPlan paramCount hasDefault maskCount = some (changes, defaults)) :
    changes ≥ 1 := by
  unfold composeMaskPlan at h
  split at h <;> simp_all <;> omega

def composeMemberABI (sourceParamCount valueParamCount maskCount : Nat)
    (hasDefault isStatic isSuspend hasAnnotation hasComposer masksAreInt : Bool) : Bool :=
  !isStatic && !isSuspend && hasAnnotation && hasComposer && masksAreInt &&
    ((composeMaskPlan valueParamCount hasDefault maskCount).map Prod.fst ==
      some (max 1 ((sourceParamCount + 10) / 10)))

theorem compose_member_abi_iff (sourceParamCount valueParamCount maskCount : Nat)
    (hasDefault isStatic isSuspend hasAnnotation hasComposer masksAreInt : Bool) :
    composeMemberABI sourceParamCount valueParamCount maskCount
        hasDefault isStatic isSuspend hasAnnotation hasComposer masksAreInt = true ↔
      isStatic = false ∧ isSuspend = false ∧ hasAnnotation = true ∧ hasComposer = true ∧
      masksAreInt = true ∧
      maskCount = max 1 ((sourceParamCount + 10) / 10) +
        (if hasDefault then (valueParamCount + 30) / 31 else 0) := by
  have counts :
      ((composeMaskPlan valueParamCount hasDefault maskCount).map Prod.fst ==
        some (max 1 ((sourceParamCount + 10) / 10))) = true ↔
      maskCount = max 1 ((sourceParamCount + 10) / 10) +
        (if hasDefault then (valueParamCount + 30) / 31 else 0) := by
    simp only [beq_iff_eq]
    unfold composeMaskPlan
    split <;> simp_all <;> omega
  simp only [composeMemberABI, Bool.and_eq_true, counts, and_assoc]
  cases isStatic <;> cases isSuspend <;> simp

end ParserProofs
