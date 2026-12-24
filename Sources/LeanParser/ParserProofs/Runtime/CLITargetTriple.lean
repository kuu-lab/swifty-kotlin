import ParserProofs.CLIInputParsingPlans

namespace ParserProofs.Runtime.CLITargetTriple

structure ScanInput where
  graphemes : ByteArray

structure ScanResult where
  kind : UInt8
  archEnd : Nat := 0
  vendorEnd : Nat := 0
  osEnd : Nat := 0
  versionEnd : Nat := 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match ParserProofs.CLITargetTriple.parse input.graphemes with
  | .invalid => { kind := 0 }
  | .wasi => { kind := 1 }
  | .js => { kind := 2 }
  | .components archEnd vendorEnd osEnd versionEnd =>
    { kind := 3, archEnd, vendorEnd, osEnd, versionEnd }

end ParserProofs.Runtime.CLITargetTriple
