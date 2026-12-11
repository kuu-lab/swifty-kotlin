import ParserProofs.SemaLookupImport
import ParserProofs.TextReferenceSelection

set_option warningAsError true

/- Consolidated LookupImport modules. Declarations remain in their original namespaces. -/

/-
Record-shaped adapted reference routing scan for the generated word binding.
Input words: [inputCount, paramCount, targetCells..., paramFlags...] as one
flat array (the original ABI layout); validation failures yield valid = 0.
-/

namespace ParserProofs.Runtime.AdaptedReferenceRouting

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  routes : Array UInt64

def encodeKind : ParserProofs.RouteKind → UInt64
  | .missingDefault => 0
  | .varargSpread => 1
  | .varargArray => 2
  | .direct => 3
  | .unfilled => 4

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

-- @describe word ParserProofs.Runtime.AdaptedReferenceRouting.run
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then ⟨0, #[]⟩ else
  let inputCountInputs := (inputAt values 0).toNat
  let paramCount := (inputAt values 1).toNat
  if values.size != 2 + inputCountInputs + paramCount then ⟨0, #[]⟩ else
  let targetOf := fun i =>
    let cell := inputAt values (2 + i)
    if cell == 0 then none else some (cell.toNat - 1)
  let hasDefaultAt := fun param =>
    inputAt values (2 + inputCountInputs + param) &&& 1 != 0
  let isVarargAt := fun param =>
    inputAt values (2 + inputCountInputs + param) &&& 2 != 0
  let routes := (List.range paramCount).map fun param =>
    encodeKind (ParserProofs.routeParam targetOf inputCountInputs hasDefaultAt isVarargAt param)
  ⟨1, routes.toArray⟩

end ParserProofs.Runtime.AdaptedReferenceRouting

/-
Record-shaped adapted reference target and capture selection for the
generated word binding. Every input field is a fact extracted on the Swift
side; the decision itself is the pure `ParserProofs.AdaptedReferenceTarget`
logic.
-/

namespace ParserProofs.Runtime.AdaptedReferenceTarget

open ParserProofs.AdaptedReferenceTarget

structure Input where
  sourcePresent : Bool
  sourceConstructor : Bool
  sourceStatic : Bool
  sourceOwnerInner : Bool
  collectionPresent : Bool
  collectionConstructor : Bool
  collectionStatic : Bool
  collectionOwnerInner : Bool
  collectionSupported : Bool
  foreignPresent : Bool
  foreignConstructor : Bool
  foreignStatic : Bool
  foreignOwnerInner : Bool
  textPresent : Bool
  textConstructor : Bool
  textStatic : Bool
  textOwnerInner : Bool
  hasReference : Bool
  extensionInProgram : Bool
  extensionInImports : Bool
  textExtensionReceiver : Bool
  unbound : Bool

structure Result where
  target : UInt8
  constructor : Bool
  member : Bool
  extensionMember : Bool
  innerConstructor : Bool
  needsBound : Bool
  needsDispatch : Bool
  missingTarget : Bool

def encodeTarget : TargetKind → UInt8
  | .none => 0
  | .source => 1
  | .collectionMap => 2
  | .foreign => 3
  | .text => 4

private def candidate (present isConstructor isStatic ownerIsInner : Bool) : Candidate :=
  ⟨present, isConstructor, isStatic, ownerIsInner⟩

def factsOf (input : Input) : Facts :=
  { source := candidate input.sourcePresent input.sourceConstructor input.sourceStatic input.sourceOwnerInner
    collection := candidate input.collectionPresent input.collectionConstructor input.collectionStatic input.collectionOwnerInner
    collectionSupported := input.collectionSupported
    foreign := candidate input.foreignPresent input.foreignConstructor input.foreignStatic input.foreignOwnerInner
    text := candidate input.textPresent input.textConstructor input.textStatic input.textOwnerInner
    hasReference := input.hasReference
    extensionInProgram := input.extensionInProgram
    extensionInImports := input.extensionInImports
    textExtensionReceiver := input.textExtensionReceiver
    unbound := input.unbound }

-- @describe word ParserProofs.Runtime.AdaptedReferenceTarget.run
def run (input : Input) : Result :=
  let result := ParserProofs.AdaptedReferenceTarget.plan (factsOf input)
  { target := encodeTarget result.target
    constructor := result.constructor
    member := result.member
    extensionMember := result.extensionMember
    innerConstructor := result.innerConstructor
    needsBound := result.needsBound
    needsDispatch := result.needsDispatch
    missingTarget := result.missingTarget }

end ParserProofs.Runtime.AdaptedReferenceTarget

namespace ParserProofs.Runtime.ClassifierLookupFFI

open ParserProofs.ClassifierLookup

@[extern "kswiftk_lean_classifier_lookup_query"]
opaque query (context : USize) (operation : UInt8) : BaseIO UInt8

def nextScope (context : USize) : BaseIO (Option (ScopeKind × Bool)) := do
  let code ← query context 0
  let hasMatches := code &&& 1 != 0
  return match code >>> 1 with
    | 1 => some (.ordinary, hasMatches)
    | 2 => some (.file, hasMatches)
    | 3 => some (.explicitImport, hasMatches)
    | 4 => some (.defaultImport, hasMatches)
    | 5 => some (.starImport, hasMatches)
    | _ => none

@[export kswiftk_lean_classifier_lookup_compute]
def compute (context : USize) : IO UInt64 := do
  let winner ← select {
    next := nextScope context
    saveFile := discard (query context 1)
    saveStar := discard (query context 2)
    splitDefaults := return (← query context 3) != 0
  }
  return match winner with
    | .none => 0
    | .current => 1
    | .file => 2
    | .builtin => 3
    | .starImport => 4
    | .defaultImport => 5

end ParserProofs.Runtime.ClassifierLookupFFI

set_option warningAsError true

namespace ParserProofs.Runtime.ExplicitImportTier

open ParserProofs.ExplicitImportTier

structure ScanInput where
  words : Array UInt64
  phase : UInt64

structure ScanResult where
  words : Array UInt64

private def bit0 (word : UInt64) : Bool := word.toNat % 2 == 1
private def bit1 (word : UInt64) : Bool := (word.toNat / 2) % 2 == 1
private def bit2 (word : UInt64) : Bool := (word.toNat / 4) % 2 == 1

private def parsePath (words : List UInt64) : Option (List Nat × List UInt64) :=
  match words with
  | [] => none
  | lengthWord :: rest =>
    let length := lengthWord.toNat
    if rest.length < length then
      none
    else
      some ((rest.take length).map fun word => word.toNat, rest.drop length)

private def parseImports : Nat → List UInt64 → Option (List ImportFact × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, flags :: aliasWord :: rest =>
    match parsePath rest with
    | none => none
    | some (path, remainingAfterPath) =>
      match parseImports count remainingAfterPath with
      | none => none
      | some (imports, remaining) =>
        some ({
          path := path
          aliasName := if bit1 flags then some aliasWord.toNat else none
          isWildcard := bit0 flags
        } :: imports, remaining)
  | _ + 1, _ => none

private def parseCandidates : Nat → List UInt64 → Option (List CandidateFact × List UInt64)
  | 0, rest => some ([], rest)
  | count + 1, flags :: rest =>
    match parsePath rest with
    | none => none
    | some (fqName, remainingAfterPath) =>
      match parseCandidates count remainingAfterPath with
      | none => none
      | some (candidates, remaining) =>
        some ({
          fqName := fqName
          isTopLevelNonExtensionFunction := bit0 flags
          functionalLiteralFit := bit1 flags
          probeViable := bit2 flags
        } :: candidates, remaining)
  | _ + 1, _ => none

private def decodeFacts (words : Array UInt64) : Option Facts :=
  match words.toList with
  | version :: flags :: calleeWord :: rest =>
    if version != 1 then
      none
    else
      match parsePath rest with
      | none => none
      | some (packagePath, importCountWord :: afterImportCount) =>
        match parseImports importCountWord.toNat afterImportCount with
        | none => none
        | some (imports, candidateCountWord :: afterCandidateCount) =>
          match parseCandidates candidateCountWord.toNat afterCandidateCount with
          | none => none
          | some (candidates, remaining) =>
            if remaining.isEmpty then
              some {
                packagePath := packagePath
                calleeName := if bit0 flags then some calleeWord.toNat else none
                hasApplicableImplicitMembers := bit1 flags
                hasFunctionalLiteralArgs := bit2 flags
                imports := imports
                candidates := candidates
              }
            else
              none
        | some (_, []) => none
      | some (_, []) => none
  | _ => none

private def decodePhase : UInt64 → Option SelectionPhase
  | 0 => some .structural
  | 1 => some .applicability
  | 2 => some .final
  | _ => none

private def encodeSelection : Option (List (CandidateFact × Nat)) → Array UInt64
  | none => #[0]
  | some entries =>
    ([(1 : UInt64)] ++ entries.map fun entry => UInt64.ofNat entry.2).toArray

-- @describe word ParserProofs.Runtime.ExplicitImportTier.run
def run (input : ScanInput) : ScanResult :=
  match decodeFacts input.words, decodePhase input.phase with
  | some facts, some phase =>
    ⟨encodeSelection (candidatesForPhase facts phase)⟩
  | _, _ => ⟨#[2]⟩

end ParserProofs.Runtime.ExplicitImportTier

namespace ParserProofs.Runtime.ImportedMethodResolutionFFI

open ImportedMethodResolution

@[extern "kswiftk_lean_imported_method_read_word"]
private opaque readWord (context : USize) (index : USize) : UInt64

@[extern "kswiftk_lean_imported_method_read_signature"]
private opaque readSignature (context : USize) (source : UInt8) (index : USize) : IO ByteArray

@[extern "kswiftk_lean_imported_method_load_shape"]
private opaque loadShape (context : USize) (index : USize) : IO UInt64

private def decodeShape (tag arity : UInt64) : Option Shape :=
  if tag == 0 then none else some ⟨arity, tag == 2⟩

@[export kswiftk_lean_imported_method_resolve]
def resolve (context count : USize) (arity : UInt64) (isSuspend : UInt8) : IO UInt64 := do
  let mut candidates := []
  for i in [:count.toNat] do
    let word := fun field => readWord context (USize.ofNat (i * 5 + field))
    let compactTag := word 1
    candidates := {
      index := i
      symbolID := word 0
      isIndexed := compactTag != 0
      compactShape := if compactTag < 2 then none else decodeShape (compactTag - 1) (word 2)
      shellShape := decodeShape (word 3) (word 4)
    } :: candidates
  let signatures : Signatures IO := {
    requested := readSignature context 0 0
    indexed := fun i => readSignature context 1 (USize.ofNat i)
    loadShape := fun i => do
      let encoded ← loadShape context (USize.ofNat i)
      return if encoded == (0xffffffffffffffff : UInt64) then none else some ⟨encoded / 2, encoded % 2 == 1⟩
    mangled := fun i => readSignature context 2 (USize.ofNat i)
  }
  return match ← ImportedMethodResolution.resolve ⟨arity, isSuspend != 0⟩ candidates.reverse signatures with
    | none => 0
    | some index => UInt64.ofNat (index + 1)

end ParserProofs.Runtime.ImportedMethodResolutionFFI

namespace ParserProofs.Runtime.ImportedNominalLayoutValidation

open ParserProofs.ImportedNominalLayoutValidation
open ParserProofs.JSONRPCFrame (ByteInput)

structure Input where
  bytes : ByteArray
  kind : UInt64
  maximum : UInt64

structure Result where
  valid : UInt64
  accepted : UInt64

-- @describe word ParserProofs.Runtime.ImportedNominalLayoutValidation.run
def run (input : Input) : Result :=
  let bytes := ByteInput.ofArray input.bytes
  let maximum := input.maximum.toNat
  if input.kind == 0 then
    ⟨1, if validIndex bytes 0 bytes.size maximum then 1 else 0⟩
  else if input.kind == 1 then
    ⟨1, if validateSlots bytes false maximum then 1 else 0⟩
  else if input.kind == 2 then
    ⟨1, if validateSlots bytes true maximum then 1 else 0⟩
  else
    ⟨0, 0⟩

end ParserProofs.Runtime.ImportedNominalLayoutValidation

namespace ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI

open ImportedObjectDispatchReceivers

@[extern "kswiftk_lean_imported_object_dispatch_read_word"]
private opaque readWord (context index : USize) : UInt64

@[extern "kswiftk_lean_imported_object_dispatch_query"]
private opaque query (context : USize) (operation : UInt8) (first second : UInt64) : IO UInt64

private def optional (word : UInt64) : Option UInt64 :=
  if word == 0 then none else some word

@[export kswiftk_lean_imported_object_dispatch_resolve]
def resolve (context : USize) (name : UInt64) (importCount candidateCount : USize) : IO UInt64 := do
  let mut imports := #[]
  for i in [:importCount.toNat] do
    let word := fun field => readWord context (USize.ofNat (3 * i + field))
    let decl : Import := ⟨i, word 0 != 0, optional (word 1), optional (word 2)⟩
    if decl.isVisibleAs name then
      imports := imports.push decl
  if imports.isEmpty then
    return 1

  let readOptional := fun operation symbol => optional <$> query context operation symbol 0
  let readFlag := fun operation symbol => (· != 0) <$> query context operation symbol 0
  let lookup : Lookup IO := {
    functionName := readOptional 0
    accessorProperty := readOptional 1
    parent := readOptional 2
    isProperty := readFlag 3
    symbolName := readOptional 4
    extensionOwner := readOptional 5
    isDispatchOwner := readFlag 6
    lookupImport := fun decl => UInt64.toNat <$> query context 7 (UInt64.ofNat decl.index)
      (if decl.wildcard then 0 else 1)
    isJavaMethod := readFlag 8
    companion := fun i => readOptional 9 (UInt64.ofNat i)
    derivedObject := fun i owner => optional <$> query context 10 (UInt64.ofNat i) owner
  }
  for i in [:candidateCount.toNat] do
    let candidate := readWord context (USize.ofNat (3 * importCount.toNat + i))
    if let some owner ← resolveCandidate lookup imports candidate then
      discard <| query context 11 candidate owner
  return 1

end ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI

/-
Record-shaped symbol recognition for the generated scalar binding.
-/

namespace ParserProofs.Runtime.SymbolRecognition

structure RecognitionInput where
  first : UInt8
  second : UInt8
  third : UInt8
  fourth : UInt8
  fifth : UInt8
  count : UInt8

structure RecognitionResult where
  matched : UInt8
  consumed : UInt8
  symbolCode : UInt8

-- @describe scalar ParserProofs.Runtime.SymbolRecognition.run
def run (input : RecognitionInput) : RecognitionResult :=
  let bytes := [input.first, input.second, input.third, input.fourth, input.fifth].take input.count.toNat
  match SymbolRecognition.recognize bytes with
  | none => ⟨0, 0, 0⟩
  | some result => ⟨1, UInt8.ofNat result.consumed, UInt8.ofNat result.symbolCode⟩

end ParserProofs.Runtime.SymbolRecognition

/-
Byte-array text reference target selection for the generated word binding.

Input byte layout (all integers little-endian u64, every string a u64 byte
count followed by its UTF-8 bytes):

  hasLibraryEntry
  when hasLibraryEntry = 1:
    adaptationKind (0 none, 1 charIteratorNext, 2 other)
    hasExtensionReceiver, methodIsStatic, methodIsConstructor, methodIsSuspend
    owner, name
    anyVarargDeclarations
  hasSourcePath, sourcePath
  hasReceiverReferenceName, receiverReferenceName
  receiverIsNullable
  functionName
  parameterCount, then that many parameter descriptors
  operationCount, then per row: name, receiver, parameterCount, and per
  parameter: descriptor, variadic, hasFallback

Output words: [valid, decision, operationIndexPlusOne] with decision
0 = none, 1 = charIteratorNext, 2 = facade, 3 = operation.
-/

namespace ParserProofs.Runtime.TextReferenceSelection

open ParserProofs.TextReferenceSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  valid : UInt64
  decision : UInt64
  operationIndexPlusOne : UInt64

def byteArrayOf (bytes : List UInt8) : ByteArray := ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    some ((((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0), pos + 8)
  else none

def readFlag (bytes : List UInt8) (pos : Nat) : Option (Bool × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (value, next) => some (value != 0, next)

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else none

def readStrings (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readString bytes pos with
    | none => none
    | some (text, next) =>
      match readStrings bytes next count with
      | none => none
      | some (texts, finish) => some (text :: texts, finish)

def readOptionalString (bytes : List UInt8) (pos : Nat) : Option (Option String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (present, afterFlag) =>
    match readString bytes afterFlag with
    | none => none
    | some (text, next) =>
      some (if present != 0 then some text else none, next)

/-- Reads the eight library-entry fields; only consumed when the entry flag
    was set, so a missing tail fails the whole parse. -/
def readLibraryFacts (bytes : List UInt8) (pos : Nat) : Option (LibraryFacts × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (adaptation, afterAdaptation) =>
    match readFlag bytes afterAdaptation with
    | none => none
    | some (hasExtensionReceiver, afterReceiver) =>
      match readFlag bytes afterReceiver with
      | none => none
      | some (methodIsStatic, afterStatic) =>
        match readFlag bytes afterStatic with
        | none => none
        | some (methodIsConstructor, afterConstructor) =>
          match readFlag bytes afterConstructor with
          | none => none
          | some (methodIsSuspend, afterSuspend) =>
            match readString bytes afterSuspend with
            | none => none
            | some (owner, afterOwner) =>
              match readString bytes afterOwner with
              | none => none
              | some (name, afterName) =>
                match readFlag bytes afterName with
                | none => none
                | some (anyVarargDeclarations, finish) =>
                  some (⟨adaptation, hasExtensionReceiver, methodIsStatic, methodIsConstructor,
                    methodIsSuspend, owner, name, anyVarargDeclarations⟩, finish)

def readParameter (bytes : List UInt8) (pos : Nat) : Option (CandidateParameter × Nat) :=
  match readString bytes pos with
  | none => none
  | some (descriptor, afterDescriptor) =>
    match readFlag bytes afterDescriptor with
    | none => none
    | some (variadic, afterVariadic) =>
      match readFlag bytes afterVariadic with
      | none => none
      | some (hasFallback, finish) =>
        some (⟨descriptor, variadic, hasFallback⟩, finish)

def readParameters (bytes : List UInt8) (pos : Nat) : Nat → Option (List CandidateParameter × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readParameter bytes pos with
    | none => none
    | some (parameter, next) =>
      match readParameters bytes next count with
      | none => none
      | some (parameters, finish) => some (parameter :: parameters, finish)

def readCandidate (bytes : List UInt8) (pos : Nat) : Option (Candidate × Nat) :=
  match readString bytes pos with
  | none => none
  | some (name, afterName) =>
    match readString bytes afterName with
    | none => none
    | some (receiver, afterReceiver) =>
      match readU64 bytes afterReceiver with
      | none => none
      | some (parameterCount, afterCount) =>
        match readParameters bytes afterCount parameterCount with
        | none => none
        | some (parameters, finish) =>
          some (⟨name, receiver, parameters⟩, finish)

def readCandidates (bytes : List UInt8) (pos : Nat) : Nat → Option (List Candidate × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readCandidate bytes pos with
    | none => none
    | some (candidate, next) =>
      match readCandidates bytes next count with
      | none => none
      | some (candidates, finish) => some (candidate :: candidates, finish)

def parseInput (bytes : List UInt8) : Option (Option LibraryFacts × Query × List Candidate) :=
  match readU64 bytes 0 with
  | none => none
  | some (hasLibraryEntry, afterEntry) =>
    match (if hasLibraryEntry != 0 then
        match readLibraryFacts bytes afterEntry with
        | none => none
        | some (facts, next) => some (some facts, next)
      else some (none, afterEntry)) with
    | none => none
    | some (libraryEntry, afterLibrary) =>
      match readOptionalString bytes afterLibrary with
      | none => none
      | some (sourcePath, afterPath) =>
        match readOptionalString bytes afterPath with
        | none => none
        | some (receiverReferenceName, afterReceiverName) =>
          match readFlag bytes afterReceiverName with
          | none => none
          | some (receiverIsNullable, afterNullable) =>
            match readString bytes afterNullable with
            | none => none
            | some (functionName, afterFunction) =>
              match readU64 bytes afterFunction with
              | none => none
              | some (parameterCount, afterParameterCount) =>
                match readStrings bytes afterParameterCount parameterCount with
                | none => none
                | some (parameterDescriptors, afterDescriptors) =>
                  match readU64 bytes afterDescriptors with
                  | none => none
                  | some (operationCount, afterOperationCount) =>
                    match readCandidates bytes afterOperationCount operationCount with
                    | none => none
                    | some (candidates, finish) =>
                      if finish == bytes.length then
                        some (libraryEntry, ⟨sourcePath, receiverReferenceName, receiverIsNullable,
                          functionName, parameterDescriptors⟩, candidates)
                      else none

def encodeDecision : Target → Nat × Nat
  | .none => (0, 0)
  | .charIteratorNext => (1, 0)
  | .facade => (2, 0)
  | .operation index => (3, index + 1)

-- @describe word ParserProofs.Runtime.TextReferenceSelection.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨0, 0, 0⟩
  | some (libraryEntry, query, candidates) =>
    let (decision, indexPlusOne) := encodeDecision (selectTarget libraryEntry query candidates)
    ⟨1, UInt64.ofNat decision, UInt64.ofNat indexPlusOne⟩

end ParserProofs.Runtime.TextReferenceSelection
