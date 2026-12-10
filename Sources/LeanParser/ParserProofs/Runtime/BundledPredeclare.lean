import ParserProofs.BundledPredeclare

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

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨#[0]⟩
  | some (rows, files) =>
      let encoded := ParserProofs.BundledPredeclare.encodePlan rows (ParserProofs.BundledPredeclare.plan rows files)
      ⟨(encoded.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.BundledPredeclare
