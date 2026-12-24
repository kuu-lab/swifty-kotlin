import ParserProofs.CLIInputParsingPlans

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

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨(parse input.graphemes).foldl appendJob #[]⟩

end ParserProofs.Runtime.BatchManifest
