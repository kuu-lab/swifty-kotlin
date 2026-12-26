import ParserProofs.CLIInputParsingPlans

set_option warningAsError true

section

/- Original module: BatchManifest. -/

namespace ParserProofs.Runtime.BatchManifest

open ParserProofs.BatchManifest

structure ScanInput where
  graphemes : ByteArray

structure ScanResult where
  words : Array UInt64

private def appendRange (words : Array UInt64) (field : FieldRange) : Array UInt64 :=
  (words.push field.start.toUInt64).push field.endExclusive.toUInt64

private def appendJob (words : Array UInt64) (job : Job) : Array UInt64 :=
  let words := words.push (1 + job.remainingArguments.length).toUInt64
  let words := appendRange words job.stdout
  let words := appendRange words job.stderr
  let words := appendRange words job.exitCode
  job.remainingArguments.foldl appendRange (appendRange words job.firstArgument)

-- @describe word ParserProofs.Runtime.BatchManifest.run
def run (input : ScanInput) : ScanResult :=
  ⟨(parse input.graphemes).foldl appendJob #[]⟩

end ParserProofs.Runtime.BatchManifest

end

section

/- Original module: CLITargetTriple. -/

namespace ParserProofs.Runtime.CLITargetTriple

structure ScanInput where
  graphemes : ByteArray

structure ScanResult where
  kind : UInt8
  archEnd : Nat := 0
  vendorEnd : Nat := 0
  osEnd : Nat := 0
  versionEnd : Nat := 0

-- @describe word ParserProofs.Runtime.CLITargetTriple.run
def run (input : ScanInput) : ScanResult :=
  match ParserProofs.CLITargetTriple.parse input.graphemes with
  | .invalid => { kind := 0 }
  | .wasi => { kind := 1 }
  | .js => { kind := 2 }
  | .components archEnd vendorEnd osEnd versionEnd =>
    { kind := 3, archEnd, vendorEnd, osEnd, versionEnd }

end ParserProofs.Runtime.CLITargetTriple

end
