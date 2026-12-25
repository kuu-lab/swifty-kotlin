import ParserProofs.JVMNominalTypeValidationPlans

namespace ParserProofs.Runtime.JVMJDKImportSelection

structure ScanInput where
  bytes : ByteArray
  pathLength : UInt64

structure ScanResult where
  usesKotlinPath : Bool
  recursiveImport : Bool
  includeConcurrentParent : Bool

-- @describe word ParserProofs.Runtime.JVMJDKImportSelection.run
def run (input : ScanInput) : ScanResult :=
  let pathEnd := input.pathLength.toNat
  let path := (String.fromUTF8? (input.bytes.extract 0 pathEnd)).getD ""
  let packagePath := (String.fromUTF8? (input.bytes.extract pathEnd input.bytes.size)).getD ""
  let selection := ParserProofs.JVMJDKImportSelection.select path packagePath
  ⟨selection.usesKotlinPath, selection.recursiveImport, selection.includeConcurrentParent⟩

end ParserProofs.Runtime.JVMJDKImportSelection

namespace ParserProofs.Runtime.JVMJDKPackageBoundary

structure ScanInput where
  uppercaseFlags : ByteArray

structure ScanResult where
  packageEnd : UInt64

-- @describe word ParserProofs.Runtime.JVMJDKPackageBoundary.run
def run (input : ScanInput) : ScanResult :=
  let uppercase := input.uppercaseFlags.toList.map (· != 0)
  ⟨UInt64.ofNat (ParserProofs.JVMJDKPackageBoundary.packagePrefixLength uppercase)⟩

end ParserProofs.Runtime.JVMJDKPackageBoundary
