import ParserProofs.JVMConstantPool
import ParserProofs.PhysicalTypeLowering
import ParserProofs.StdlibRuntimeSupport

namespace ParserProofs.Runtime.BoxingDecision

structure Verdict where
  unbox : Bool
  boxForCopy : Bool

-- @describe word ParserProofs.Runtime.BoxingDecision.run
def run (input : ParserProofs.BoxInput) : Verdict :=
  ⟨ParserProofs.needsUnboxing input, ParserProofs.needsBoxingForCopy input⟩

end ParserProofs.Runtime.BoxingDecision

namespace ParserProofs.Runtime.BundledPredeclare

open ParserProofs.BundledPredeclare

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU8 : List UInt8 → Option (Nat × List UInt8)
  | byte :: rest => some (byte.toNat, rest)
  | [] => none

def readU32 : List UInt8 → Option (Nat × List UInt8)
  | b0 :: b1 :: b2 :: b3 :: rest =>
      some (b0.toNat + b1.toNat * 256 + b2.toNat * 65536 + b3.toNat * 16777216, rest)
  | _ => none

def takeBytes (bytes : List UInt8) : Nat → Option (Text × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 =>
      match bytes with
      | byte :: rest =>
          match takeBytes rest count with
          | none => none
          | some (taken, remaining) => some (byte :: taken, remaining)
      | [] => none

def readText (bytes : List UInt8) : Option (Text × List UInt8) := do
  let (length, rest) ← readU32 bytes
  takeBytes rest length

def readTextList (bytes : List UInt8) : Nat → Option (List Text × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 => do
      let (text, rest) ← readText bytes
      let (texts, remaining) ← readTextList rest count
      some (text :: texts, remaining)

def readTextListPrefixed (bytes : List UInt8) : Option (List Text × List UInt8) := do
  let (count, rest) ← readU32 bytes
  readTextList rest count

def readBasenameNominal (bytes : List UInt8) : Option (BasenameNominal × List UInt8) := do
  let (basename, rest) ← readText bytes
  let (nominal, remaining) ← readText rest
  some (⟨basename, nominal⟩, remaining)

def readBasenameNominals (bytes : List UInt8) : Nat → Option (List BasenameNominal × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 => do
      let (entry, rest) ← readBasenameNominal bytes
      let (entries, remaining) ← readBasenameNominals rest count
      some (entry :: entries, remaining)

def readOptionalText (bytes : List UInt8) : Option (Option Text × List UInt8) := do
  let (present, rest) ← readU8 bytes
  if present == 0 then
    some (none, rest)
  else if present == 1 then
    let (text, remaining) ← readText rest
    some (some text, remaining)
  else
    none

def readRow (bytes : List UInt8) : Option (Row × List UInt8) := do
  let (packageFQName, rest) ← readTextListPrefixed bytes
  let (kind, rest) ← readU8 rest
  let (names, rest) ← readTextListPrefixed rest
  let (paths, rest) ← readTextListPrefixed rest
  let (basenameCount, rest) ← readU32 rest
  let (basenameNominals, rest) ← readBasenameNominals rest basenameCount
  let (bundled, rest) ← readU8 rest
  if bundled > 1 then
    none
  else
    let (skipFileIfDefined, rest) ← readTextListPrefixed rest
    let (skipSweepIfDefined, rest) ← readTextListPrefixed rest
    let (shells, rest) ← readTextListPrefixed rest
    let (firstShellTypeParameter, rest) ← readOptionalText rest
    some (({
      packageFQName := packageFQName
      kind := kind
      names := names
      paths := paths
      basenameNominals := basenameNominals
      bundledStdlibOnly := bundled == 1
      skipFileIfDefined := skipFileIfDefined
      skipSweepIfDefined := skipSweepIfDefined
      shells := shells
      firstShellTypeParameter := firstShellTypeParameter
    } : Row), rest)

def readRows (bytes : List UInt8) : Nat → Option (List Row × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 => do
      let (row, rest) ← readRow bytes
      let (rows, remaining) ← readRows rest count
      some (row :: rows, remaining)

def readNominalDecl (bytes : List UInt8) : Option (NominalDecl × List UInt8) := do
  let (kind, rest) ← readU8 bytes
  let (name, remaining) ← readText rest
  some (⟨kind, name⟩, remaining)

def readNominalDecls (bytes : List UInt8) : Nat → Option (List NominalDecl × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 => do
      let (decl, rest) ← readNominalDecl bytes
      let (decls, remaining) ← readNominalDecls rest count
      some (decl :: decls, remaining)

def readSourceFile (bytes : List UInt8) : Option (SourceFile × List UInt8) := do
  let (packageFQName, rest) ← readTextListPrefixed bytes
  let (path, rest) ← readText rest
  let (bundled, rest) ← readU8 rest
  let (hasFileScope, rest) ← readU8 rest
  if bundled > 1 || hasFileScope > 1 then
    none
  else
    let (declCount, rest) ← readU32 rest
    let (decls, rest) ← readNominalDecls rest declCount
    some (({
      packageFQName := packageFQName
      path := path
      isBundledStdlib := bundled == 1
      hasFileScope := hasFileScope == 1
      decls := decls
    } : SourceFile), rest)

def readSourceFiles (bytes : List UInt8) : Nat → Option (List SourceFile × List UInt8)
  | 0 => some ([], bytes)
  | count + 1 => do
      let (file, rest) ← readSourceFile bytes
      let (files, remaining) ← readSourceFiles rest count
      some (file :: files, remaining)

def parseInput (bytes : List UInt8) : Option (List Row × List SourceFile) := do
  let (version, rest) ← readU32 bytes
  if version != 1 then
    none
  else
    let (rowCount, rest) ← readU32 rest
    let (rows, rest) ← readRows rest rowCount
    let (fileCount, rest) ← readU32 rest
    let (files, rest) ← readSourceFiles rest fileCount
    if rest.isEmpty then some (rows, files) else none

-- @describe word ParserProofs.Runtime.BundledPredeclare.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[0]⟩
  | some (rows, files) =>
      let encoded := ParserProofs.BundledPredeclare.encodePlan rows (ParserProofs.BundledPredeclare.plan rows files)
      ⟨(encoded.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.BundledPredeclare

/-
Record-shaped bundled stdlib package selection for the generated scan binding.
Word layout version 1: source path, candidate facts, then import facts. Paths
are lengths followed by interned-name words; candidates carry symbol validity,
and imports carry the Swift-computed receiver-owner match fact.
-/

namespace ParserProofs.Runtime.BundledStdlibPackageSelection

open ParserProofs.BundledStdlibPackageSelection

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt64
  kind : UInt64
  importIndexPlusOne : UInt64

private def readWord (words : Array UInt64) (pos : Nat) : Option (UInt64 × Nat) :=
  if pos < words.size then
    some (words.getD pos 0, pos + 1)
  else
    none

private def readPath (words : Array UInt64) (pos : Nat) : Option (NamePath × Nat) := do
  let (countWord, start) ← readWord words pos
  let count := countWord.toNat
  let finish := start + count
  if finish <= words.size then
    some ((List.range count).map fun offset => words.getD (start + offset) 0, finish)
  else
    none

private def readCandidates (words : Array UInt64) (pos : Nat) : Nat → Option (List CandidateFact × Nat)
  | 0 => some ([], pos)
  | remaining + 1 => do
    let (validWord, afterValid) ← readWord words pos
    if validWord > 1 then
      none
    else
      let (package, afterPackage) ← readPath words afterValid
      let (tail, finish) ← readCandidates words afterPackage remaining
      some ({ hasSymbol := validWord == 1, package := package } :: tail, finish)

private def readImports (words : Array UInt64) (pos : Nat) : Nat → Option (List ImportFact × Nat)
  | 0 => some ([], pos)
  | remaining + 1 => do
    let (path, afterPath) ← readPath words pos
    let (matchWord, afterMatch) ← readWord words afterPath
    if matchWord > 1 then
      none
    else
      let (tail, finish) ← readImports words afterMatch remaining
      some ({ path := path, receiverMatches := matchWord == 1 } :: tail, finish)

private def parseInput (words : Array UInt64) : Option PlanInput := do
  let (version, afterVersion) ← readWord words 0
  if version != 1 then
    none
  else
    let (sourcePackage, afterSource) ← readPath words afterVersion
    let (candidateCount, afterCandidateCount) ← readWord words afterSource
    let (candidates, afterCandidates) ← readCandidates words afterCandidateCount candidateCount.toNat
    let (importCount, afterImportCount) ← readWord words afterCandidates
    let (imports, finish) ← readImports words afterImportCount importCount.toNat
    if finish == words.size then
      some {
        sourcePackage := sourcePackage
        candidates := candidates
        imports := imports
      }
    else
      none

-- @describe word ParserProofs.Runtime.BundledStdlibPackageSelection.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.words with
  | none => ⟨0, 0, 0⟩
  | some plan =>
    match choose plan with
    | .none => ⟨1, 0, 0⟩
    | .sourcePackage => ⟨1, 1, 0⟩
    | .directImport index => ⟨1, 2, UInt64.ofNat (index + 1)⟩
    | .parentImport index => ⟨1, 3, UInt64.ofNat (index + 1)⟩

end ParserProofs.Runtime.BundledStdlibPackageSelection

/-
Record-shaped string field index decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.PhysicalFieldIndex

structure FieldIndexInput where
  field : UInt8

structure FieldIndexResult where
  index : UInt8

private def decodeField (tag : UInt8) : ParserProofs.StringField :=
  match tag.toNat with
  | 0 => .data
  | 1 => .length
  | 2 => .byteCount
  | _ => .hash

-- @describe scalar ParserProofs.Runtime.PhysicalFieldIndex.run
def run (input : FieldIndexInput) : FieldIndexResult :=
  ⟨UInt8.ofNat (ParserProofs.fieldIndex (decodeField input.field))⟩

end ParserProofs.Runtime.PhysicalFieldIndex

/-
Record-shaped physical representation decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.PhysicalRepr

structure ReprInput where
  isStringStruct : UInt8

structure ReprResult where
  repr : UInt8

-- @describe scalar ParserProofs.Runtime.PhysicalRepr.run
def run (input : ReprInput) : ReprResult :=
  match ParserProofs.physicalRepr (input.isStringStruct != 0) with
  | .int64Scalar => ⟨0⟩
  | .stringStructAggregate => ⟨1⟩

end ParserProofs.Runtime.PhysicalRepr

namespace ParserProofs.Runtime.PoolPlacement

structure Request where
  occupied : UInt16
  existing : UInt16
  tag : UInt8

structure Result where
  index : UInt16
  slots : UInt8

-- @describe scalar ParserProofs.Runtime.PoolPlacement.run
def run (request : Request) : Result :=
  let hit := if request.existing == 0 then none else some request.existing.toNat
  match inline (ParserProofs.JVMConstantPool.place request.occupied.toNat hit request.tag) with
  | .full => ⟨0, 0⟩
  | .reuse index => ⟨index.toUInt16, 0⟩
  | .insert index slots => ⟨index.toUInt16, slots.toUInt8⟩

end ParserProofs.Runtime.PoolPlacement

namespace ParserProofs.Runtime.RuntimeArrayComponentFFI

open ParserProofs.RuntimeArrayComponent

@[extern "kswiftk_lean_array_component_query"]
opaque query (context : USize) (operation : UInt8) (id : UInt32) : IO UInt64

@[extern "kswiftk_lean_array_component_emit"]
opaque emit (context : USize) (reified : Bool) (id : UInt32) : IO Unit

private def decodeOptionalID (word : UInt64) : Option UInt32 :=
  if word >>> 32 == 1 then some word.toUInt32 else none

private def decodeProjection (word : UInt64) : Option Projection :=
  match (word >>> 32).toNat with
  | 1 => some (.invariant word.toUInt32)
  | 2 => some (.out word.toUInt32)
  | 3 => some .in_
  | 4 => some .star
  | _ => none

@[export kswiftk_lean_array_component_project]
def project (word : UInt64) (anyType : UInt32) : UInt64 :=
  match decodeProjection word with
  | none => 0
  | some projection => ((1 : UInt64) <<< 32) ||| (elementType anyType projection).toUInt64

@[export kswiftk_lean_array_component_plan]
def compute (context : USize) (input anyType : UInt32) (useReified : Bool) : IO Unit := do
  let lookup : Lookup IO := {
    normalize := fun id => return (← query context 0 id).toUInt32
    parameter := fun id => return decodeOptionalID (← query context 1 id)
    isReified := fun id => return (← query context 2 id) != 0
    firstBound := fun id => return decodeOptionalID (← query context 3 id)
    projection := fun id => return decodeProjection (← query context 4 id)
  }
  match ← plan lookup anyType useReified input with
  | .unknown => pure ()
  | .descriptors reified classifiers =>
    if let some parameter := reified then
      emit context true parameter
    for type in classifiers do
      emit context false type

end ParserProofs.Runtime.RuntimeArrayComponentFFI

set_option warningAsError true

namespace ParserProofs.Runtime.RuntimeObjectDiscoveryFFI

open ParserProofs.RuntimeObjectDiscovery

@[extern "kswiftk_lean_word_plan_read_input"]
opaque rdReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque rdWriteOutput (context : USize) (index value : UInt64) : IO Unit

private abbrev RDReader := ReaderT (Array UInt64) (StateT Nat Option)

private def rdWord : RDReader UInt64 := do
  let words ← read
  let cursor ← get
  let value ← words[cursor]?
  set (cursor + 1)
  return value

private def rdBytes : RDReader RDPath := do
  let count := (← rdWord).toNat
  let words ← read
  let cursor ← get
  guard (count ≤ words.size - cursor)
  let mut bytes := Array.mkEmpty count
  for _ in [0:count] do
    let byteWord ← rdWord
    guard (byteWord.toNat <= 255)
    bytes := bytes.push byteWord.toUInt8
  return bytes.toList

private def rdPaths : RDReader (List RDPath) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    reversed := (← rdBytes) :: reversed
  return reversed.reverse

private def rdNamedPaths : RDReader (List RDNamedPath) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    let name ← rdBytes
    let path ← rdBytes
    reversed := ⟨name, path⟩ :: reversed
  return reversed.reverse

private def rdABI : RDReader RDABIEvidence := do
  let primary ← rdPaths
  let secondary ← rdPaths
  let flat ← rdNamedPaths
  return ⟨primary, secondary, flat⟩

private def rdProductDirectories : RDReader (List RDProductDirectoryEvidence) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    let name ← rdBytes
    let objects ← rdPaths
    let abi ← rdABI
    reversed := ⟨name, objects, abi⟩ :: reversed
  return reversed.reverse

private def rdRoot : RDReader RDSearchRootEvidence := do
  let directObjects ← rdPaths
  let directABI ← rdABI
  let productDirectories ← rdProductDirectories
  return ⟨directObjects, directABI, productDirectories⟩

private def rdRoots : RDReader (List RDSearchRootEvidence) := do
  let count := (← rdWord).toNat
  let mut reversed := []
  for _ in [0:count] do
    reversed := (← rdRoot) :: reversed
  return reversed.reverse

private def rdInputReader : RDReader RDInput := do
  let roots ← rdRoots
  let flag ← rdWord
  if flag == 0 then
    return ⟨roots, false, [], ⟨[], [], []⟩⟩
  else if flag == 1 then
    let wholeModuleObjects ← rdNamedPaths
    let wholeModuleABI ← rdABI
    return ⟨roots, true, wholeModuleObjects, wholeModuleABI⟩
  else
    failure

def rdParseInput (words : Array UInt64) : Option RDInput := do
  let (parsed, cursor) ← (rdInputReader.run words).run 0
  guard (cursor == words.size)
  return parsed

def rdEncodePath (path : RDPath) : List UInt64 :=
  UInt64.ofNat path.length :: path.map fun byte => UInt64.ofNat byte.toNat

def rdEncodePaths (paths : List RDPath) : List UInt64 :=
  UInt64.ofNat paths.length :: paths.flatMap rdEncodePath

def rdEncodePlan (paths : List RDPath) : List UInt64 :=
  rdEncodePaths paths

def rdReadAll (context : USize) (count : Nat) : IO (Array UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (rdReadInput context index.toUInt64)
  return words

def rdWriteWords (context : USize) (words : List UInt64) : IO Unit := do
  for pair in words.zipIdx do
    rdWriteOutput context (UInt64.ofNat pair.2) pair.1

@[export kswiftk_lean_runtime_object_discovery_compute]
def rdCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let input ← rdReadAll context inputCount.toNat
  match rdParseInput input with
  | none => return failure
  | some parsed =>
    let encoded := rdEncodePlan (rdPlan parsed)
    rdWriteWords context encoded
    return UInt64.ofNat encoded.length

end ParserProofs.Runtime.RuntimeObjectDiscoveryFFI

namespace ParserProofs.Runtime.RuntimePackageRootSelection

open ParserProofs.RuntimePackageRootSelection

@[extern "kswiftk_lean_runtime_package_root_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_runtime_package_root_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readCandidates (context : USize) (count : Nat) : Option (Array Candidate) := do
  let mut candidates := Array.mkEmpty count
  for position in [:count] do
    let base := 3 + position * 2
    candidates := candidates.push {
      origin := (readWord context base.toUInt64).toNat
      status := (readWord context (base + 1).toUInt64).toNat
    }
  return candidates

private def writePlan (context : USize) (plan : Array Nat) : IO Unit := do
  for word in plan do
    writeWord context word.toUInt64

@[export kswiftk_lean_runtime_package_root_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 2 then
    return failure
  let operation := (readWord context 0).toNat
  if operation == 0 then
    if count != 2 then return failure
    let hasExecutable := readWord context 1
    if hasExecutable > 1 then return failure
    let order := searchOrder (hasExecutable == 1)
    let plan := #[order.size] ++ order
    writePlan context plan
    return plan.size.toUInt64
  if operation != 1 || count < 3 then return failure
  let isOverride := readWord context 1
  if isOverride > 1 then return failure
  let candidateCount := (readWord context 2).toNat
  if count != 3 + candidateCount * 2 then return failure
  let some candidates := readCandidates context candidateCount | return failure
  let plan := select (isOverride == 1) candidates
  if plan.size != 2 then return failure
  writePlan context plan
  return 2

end ParserProofs.Runtime.RuntimePackageRootSelection

namespace ParserProofs.Runtime.RuntimeReflectionRecord

open ParserProofs.RuntimeReflectionRecord

structure ScanInput where
  kindCount : UInt64

structure ScanResult where
  words : Array UInt64

private def encodeInputs : RecordInputs → UInt64
  | .none => 0
  | .nominal => 1
  | .function => 2
  | .constructor => 3

private def encodeLookup : SignatureLookup → UInt64
  | .materialize => 0
  | .knownOnly => 1

private def encodeProjection (projection : CallableProjection) : UInt64 :=
  let source : UInt64 := match projection.aritySource with
    | .zero => 0
    | .signature => 1
    | .index => 2
  source ||| (if projection.isSuspend then 4 else 0) ||| (if projection.isInline then 8 else 0)

-- @describe word ParserProofs.Runtime.RuntimeReflectionRecord.run
def run (input : ScanInput) : ScanResult :=
  let kinds := (Array.range input.kindCount.toNat).map (fun kind => encodeInputs (recordInputs kind))
  let lookups := #[encodeLookup (signatureLookup false), encodeLookup (signatureLookup true)]
  let projections := (Array.range 32).map fun row =>
    encodeProjection (projectCallable
      (row.testBit 0) (row.testBit 1) (row.testBit 2) (row.testBit 3) (row.testBit 4))
  ⟨kinds ++ lookups ++ projections⟩

end ParserProofs.Runtime.RuntimeReflectionRecord

/-
Record-shaped runtime variant selection for the generated scan binding.
Variants arrive as flat 5-words-per-variant records
(category, usage, platform, environment, elements).
-/

namespace ParserProofs.Runtime.RuntimeVariant

open ParserProofs.RuntimeVariant

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  position : UInt64

private def decodeVariants (words : Array UInt64) : Array RVVariant :=
  let count := words.size / 5
  (List.range count).toArray.map fun index =>
    let base := index * 5
    ({ category := words[base]!.toNat
       usage := words[base + 1]!.toNat
       platform := words[base + 2]!.toNat
       environment := words[base + 3]!.toNat
       elements := words[base + 4]!.toNat } : RVVariant)

-- @describe word ParserProofs.Runtime.RuntimeVariant.run
def run (input : Input) : Result :=
  match rvSelect (decodeVariants input.words) with
  | none => ⟨0, 0⟩
  | some position => ⟨1, position.toUInt64⟩

end ParserProofs.Runtime.RuntimeVariant

set_option warningAsError true

namespace ParserProofs.Runtime.StdlibArtifactCompatibilityFFI

open ParserProofs.StdlibArtifactCompatibility

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readUnits (context : USize) (start count : Nat) : Option (List Nat) := do
  let mut units : List Nat := []
  for index in List.range count do
    let unit := readInput context (UInt64.ofNat (start + index))
    if unit > 65535 then
      none
    units := unit.toNat :: units
  return units.reverse

private def readOptionalUnits (context : USize) (inputCount start : Nat) :
    Option (Option (List Nat) × Nat) := do
  if start > inputCount || inputCount - start < 2 then
    none
  let present := readInput context (UInt64.ofNat start)
  if present > 1 then
    none
  let count := (readInput context (UInt64.ofNat (start + 1))).toNat
  if count > inputCount - start - 2 then
    none
  let units ← readUnits context (start + 2) count
  return (if present == 1 then some units else none, start + 2 + count)

private def rejectionCode : Rejection → Nat
  | .formatVersion => 2
  | .moduleName => 3
  | .libraryKind => 4
  | .kotlinLanguageVersion => 5
  | .compilerVersion => 6
  | .target => 7
  | .profile => 8
  | .manifestHash => 9

private def profileCode : Profile → Nat
  | .full => 0
  | .minimal => 1

private def writeDecision (context : USize) (decision : Decision) : IO UInt64 := do
  let (code, version, profile) := match decision with
    | .compatible formatVersion declaredProfile =>
      (formatVersion - 1, formatVersion, declaredProfile)
    | .rejected reason declaredProfile =>
      (rejectionCode reason, 0, declaredProfile)
  writeOutput context 0 (UInt64.ofNat code)
  writeOutput context 1 (UInt64.ofNat version)
  writeOutput context 2 (UInt64.ofNat (profileCode profile))
  return 3

@[export kswiftk_lean_stdlib_artifact_compatibility_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 2 then return failure
  let versionPresent := readInput context 0
  if versionPresent > 1 then return failure
  let rawVersion := (readInput context 1).toNat
  let version := if versionPresent == 1 then some rawVersion else none
  let mut cursor := 2
  let some (moduleName, afterModuleName) := readOptionalUnits context count cursor | return failure
  cursor := afterModuleName
  let some (libraryKind, afterLibraryKind) := readOptionalUnits context count cursor | return failure
  cursor := afterLibraryKind
  let some (kotlinVersion, afterKotlinVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterKotlinVersion
  let some (expectedKotlinVersion, afterExpectedKotlinVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterExpectedKotlinVersion
  let some (compilerVersion, afterCompilerVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterCompilerVersion
  let some (expectedCompilerVersion, afterExpectedCompilerVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterExpectedCompilerVersion
  let some (target, afterTarget) := readOptionalUnits context count cursor | return failure
  cursor := afterTarget
  let some (expectedTarget, afterExpectedTarget) := readOptionalUnits context count cursor | return failure
  cursor := afterExpectedTarget
  let some (rawProfile, afterProfile) := readOptionalUnits context count cursor | return failure
  cursor := afterProfile
  let some (requestedProfile, afterRequestedProfile) := readOptionalUnits context count cursor | return failure
  cursor := afterRequestedProfile
  let some (stdlibManifestHash, afterHash) := readOptionalUnits context count cursor | return failure
  cursor := afterHash
  let some (expectedManifestHash, afterExpectedHash) := readOptionalUnits context count cursor | return failure
  if afterExpectedHash != count then return failure
  let some expectedKotlinVersion := expectedKotlinVersion | return failure
  let some expectedCompilerVersion := expectedCompilerVersion | return failure
  let some expectedTarget := expectedTarget | return failure
  let some requestedProfile := requestedProfile | return failure
  let some expectedManifestHash := expectedManifestHash | return failure
  writeDecision context (compatibilityDecision version moduleName libraryKind kotlinVersion compilerVersion
    target rawProfile stdlibManifestHash expectedKotlinVersion expectedCompilerVersion expectedTarget
    requestedProfile expectedManifestHash)

end ParserProofs.Runtime.StdlibArtifactCompatibilityFFI

namespace ParserProofs.Runtime.StdlibArtifactResolutionFFI

open ParserProofs.StdlibArtifactResolution

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index word : UInt64) : IO Unit

def readAll (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (readWord context (UInt64.ofNat index))
  return words.toList

def writeWords (context : USize) : List UInt64 → Nat → IO Unit
  | [], _ => pure ()
  | word :: rest, index => do
    writeWord context (UInt64.ofNat index) word
    writeWords context rest (index + 1)

def encodeString (value : String) : List UInt64 :=
  let bytes := value.toUTF8.toList
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

def encodeStrings (values : List String) : List UInt64 :=
  UInt64.ofNat values.length :: values.flatMap encodeString

def decodeExplicitStatus : UInt64 → Option ExplicitArtifactStatus
  | 0 => some .absent
  | 1 => some .pending
  | 2 => some .valid
  | 3 => some .invalid
  | _ => none

def decodePackagedStatus : UInt64 → Option PackagedArtifactStatus
  | 0 => some .missing
  | 1 => some .invalid
  | 2 => some .valid
  | _ => none

def decodeCacheStatus : UInt64 → Option CacheDirectoryStatus
  | 0 => some .pending
  | 1 => some .available
  | 2 => some .unavailable
  | _ => none

def parseResolutionInput (words : List UInt64) :
    Option (ExplicitArtifactStatus × Option Nat × List PackagedArtifactStatus × CacheDirectoryStatus) :=
  match words with
  | explicitWord :: cacheWord :: countWord :: checkedCountWord :: statuses =>
    let candidateCount := if countWord == 18446744073709551615 then none else some countWord.toNat
    if checkedCountWord.toNat != statuses.length then none
    else if candidateCount.isNone && !statuses.isEmpty then none
    else do
      match candidateCount with
      | some count =>
        if count > 6 || statuses.length > count then none else pure ()
      | none => pure ()
      let explicit ← decodeExplicitStatus explicitWord
      let cache ← decodeCacheStatus cacheWord
      let checked ← statuses.mapM decodePackagedStatus
      some (explicit, candidateCount, checked, cache)
  | _ => none

def encodeAction (action : ResolutionAction) : List UInt64 :=
  let (code, index) := actionWords action
  [UInt64.ofNat code, UInt64.ofNat index]

@[export kswiftk_lean_stdlib_artifact_candidate_paths_compute]
def candidatePathsCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount != 1 then return failure
  let profile := readWord context 0
  if profile > 1 then return failure
  let encoded := encodeStrings (artifactCandidatePaths profile.toNat)
  writeWords context encoded 0
  return UInt64.ofNat encoded.length

@[export kswiftk_lean_stdlib_artifact_resolution_compute]
def resolutionCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let input ← readAll context inputCount.toNat
  match parseResolutionInput input with
  | none => return failure
  | some (explicit, candidateCount, checked, cache) =>
    let action := nextAction explicit candidateCount checked cache
    let encoded := encodeAction action
    writeWords context encoded 0
    return UInt64.ofNat encoded.length

end ParserProofs.Runtime.StdlibArtifactResolutionFFI

namespace ParserProofs.Runtime.StdlibDelegateFactory

open ParserProofs.StdlibDelegateFactory

structure Input where
  shape : UInt8
  name : UInt32
  lazyName : UInt32
  observableName : UInt32
  vetoableName : UInt32
  notNullName : UInt32

structure Result where
  kind : UInt8

private def decodeShape : UInt8 → Shape
  | 1 => .bareName
  | 2 => .bareCall
  | 3 => .memberCall
  | 4 => .callOfMember
  | _ => .other

private def namedKind (input : Input) : Kind :=
  if input.name == input.lazyName then .lazy
  else if input.name == input.observableName then .observable
  else if input.name == input.vetoableName then .vetoable
  else if input.name == input.notNullName then .notNull
  else .custom

private def encodeKind : Kind → UInt8
  | .custom => 0
  | .lazy => 1
  | .observable => 2
  | .vetoable => 3
  | .notNull => 4

-- @describe scalar ParserProofs.Runtime.StdlibDelegateFactory.run
def run (input : Input) : Result :=
  ⟨encodeKind (select (decodeShape input.shape) (namedKind input))⟩

end ParserProofs.Runtime.StdlibDelegateFactory

/-
Record-shaped stdlib package inclusion for the generated scan binding.
Input starts with `[profile, exactCount, exacts..., prefixCount, prefixes...]`,
where every string is length-prefixed bytes. The remaining words are either
`[0, packageCount, packages...]` or `[1, source words...]`; the trailing array
reproduces the original decision or `[include, package bytes...]` encoding.
Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.StdlibPackageInclusion

open ParserProofs.StdlibPackageInclusion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def parseStringBytes (words : List UInt64) (wordCount : Nat) :
    Option (SPBytes × List UInt64 × Nat) :=
  match words with
  | [] => none
  | countWord :: rest =>
    let count := countWord.toNat
    let restCount := wordCount - 1
    if restCount < count then
      none
    else
      let bytes := (rest.take count).map fun word => UInt8.ofNat (word.toNat % 256)
      some (bytes, rest.drop count, restCount - count)

private def parseStringsRev : Nat → List UInt64 → Nat → List SPBytes →
    Option (List SPBytes × List UInt64 × Nat)
  | 0, rest, wordCount, acc => some (acc.reverse, rest, wordCount)
  | count + 1, words, wordCount, acc =>
    match parseStringBytes words wordCount with
    | none => none
    | some (bytes, rest, restCount) =>
      parseStringsRev count rest restCount (bytes :: acc)

private def parseStrings (count : Nat) (words : List UInt64) (wordCount : Nat) :
    Option (List SPBytes × List UInt64 × Nat) :=
  parseStringsRev count words wordCount []

private def parseConfig (words : List UInt64) : Option (SPInput × List UInt64) :=
  match words with
  | profileWord :: exactCountWord :: rest =>
    match parseStrings exactCountWord.toNat rest (words.length - 2) with
    | none => none
    | some (exact, afterExact, exactRemaining) =>
      match afterExact with
      | [] => none
      | prefixCountWord :: afterPrefixCount =>
        match parseStrings prefixCountWord.toNat afterPrefixCount (exactRemaining - 1) with
        | none => none
        | some (prefixes, payload, _) =>
          some ({
            profile := profileWord.toNat,
            exactExcluded := exact,
            prefixExcluded := prefixes,
            packages := []
          }, payload)
  | _ => none

-- @describe word ParserProofs.Runtime.StdlibPackageInclusion.run
def run (input : Input) : Result :=
  match parseConfig input.words.toList with
  | some (baseInput, 0 :: packageCountWord :: payload) =>
    match parseStrings packageCountWord.toNat payload payload.length with
    | some (packages, [], 0) =>
      let decisions := spDecisions { baseInput with packages }
      ⟨1, ((UInt64.ofNat decisions.length :: decisions.map fun decision => if decision then 1 else 0) : List UInt64).toArray⟩
    | _ => ⟨0, #[]⟩
  | some (baseInput, 1 :: source) =>
    let package := spDeclaredPackage source
    let includeWord : UInt64 := if spIncludes baseInput package then 1 else 0
    ⟨1, (includeWord :: package.map fun byte => UInt64.ofNat byte.toNat).toArray⟩
  | _ => ⟨0, #[]⟩

end ParserProofs.Runtime.StdlibPackageInclusion

/-
Record-shaped stdlib template expansion scan for the generated scan binding.
Lines are flat 19-word records (cls, typeCount, 16 type slots, flags).
Output: status/line/reason fixed with (role, mask, kind) triples flattened
in the trailing array on success.
-/

namespace ParserProofs.Runtime.StdlibTemplate

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  line : UInt64
  reason : UInt64
  triples : Array UInt64

private def decodeLines (words : Array UInt64) : List STLine :=
  let count := words.size / 19
  (List.range count).map fun i =>
    let base := i * 19
    let typeCount := (words[base + 1]!).toNat
    let types := ((List.range 16).toArray.filterMap fun j =>
      if j < typeCount then some (words[base + 2 + j]!).toNat else none)
    ⟨words[base]!.toNat, typeCount, types, (words[base + 18]!).toNat⟩

private def reasonCode : Nat → Nat := id

-- @describe word ParserProofs.Runtime.StdlibTemplate.run
def run (input : Input) : Result :=
  match stScan (decodeLines input.words) with
  | .inl plan =>
    let triples := ((List.range plan.roles.length).flatMap fun i =>
      let (m, k) := plan.conds[i]!
      [UInt64.ofNat plan.roles[i]!, UInt64.ofNat m, UInt64.ofNat k]).toArray
    ⟨1, 0, 0, triples⟩
  | .inr e =>
    match e with
    | .eofMissingSections => ⟨0, 0, 11, #[]⟩
    | .eofUnterminated => ⟨0, 0, 12, #[]⟩
    | .at line reason => ⟨0, UInt64.ofNat line, UInt64.ofNat (reasonCode reason), #[]⟩

end ParserProofs.Runtime.StdlibTemplate

/-
Record-shaped value class carrier decision for the generated word binding.
-/

namespace ParserProofs.Runtime.ValueClassCarrier

structure Input where
  nullable : UInt8
  underlyingIsReference : UInt8
  underlyingIsNullable : UInt8

structure Result where
  code : UInt64

-- @describe word ParserProofs.Runtime.ValueClassCarrier.run
def run (input : Input) : Result :=
  let choice := ParserProofs.carrierStep (input.nullable != 0) (input.underlyingIsReference != 0) (input.underlyingIsNullable != 0)
  let code : UInt64 := match choice with
    | .eraseUnderlying => 0
    | .nullableReferenceUnderlying => 1
    | .keepBoxed => 2
  ⟨code⟩

end ParserProofs.Runtime.ValueClassCarrier

/-
Record-shaped value class read plan decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.ValueClassReadPlan

structure ReadPlanInput where
  executingConstructorThis : UInt8
  valueClassReceiver : UInt8
  nullableUnderlyingReceiver : UInt8
  nullableUnderlyingRepresentation : UInt8
  primitivePayloadUnbox : UInt8
  nullableReferenceBackedReceiver : UInt8
  nonNullValueClassReceiver : UInt8
  receiverAlreadyRawPayload : UInt8

structure ReadPlanResult where
  action : UInt8
  usesZeroClassID : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

-- @describe scalar ParserProofs.Runtime.ValueClassReadPlan.run
def run (input : ReadPlanInput) : ReadPlanResult :=
  let semantic : ParserProofs.ValueClassReadPlan.Input := {
    executingConstructorThis := boolOf input.executingConstructorThis
    valueClassReceiver := boolOf input.valueClassReceiver
    nullableUnderlyingReceiver := boolOf input.nullableUnderlyingReceiver
    nullableUnderlyingRepresentation := boolOf input.nullableUnderlyingRepresentation
    primitivePayloadUnbox := boolOf input.primitivePayloadUnbox
    nullableReferenceBackedReceiver := boolOf input.nullableReferenceBackedReceiver
    nonNullValueClassReceiver := boolOf input.nonNullValueClassReceiver
    receiverAlreadyRawPayload := boolOf input.receiverAlreadyRawPayload
  }
  let action : UInt8 := match ParserProofs.ValueClassReadPlan.readAction semantic with
    | .keepRuntimeRead => 0
    | .copyNullableUnderlyingRawPayload => 1
    | .normalizePrimitivePayload => 2
    | .unboxNullableReferenceBox => 3
    | .copyPayload => 4
  {
    action := action
    usesZeroClassID := if ParserProofs.ValueClassReadPlan.usesZeroClassID semantic then 1 else 0
  }

end ParserProofs.Runtime.ValueClassReadPlan
