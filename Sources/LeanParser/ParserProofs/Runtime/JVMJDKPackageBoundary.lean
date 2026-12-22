import ParserProofs.JVMJDKClasspathPlanning

namespace ParserProofs.Runtime.JVMJDKPackageBoundary

structure ScanInput where
  uppercaseFlags : ByteArray

structure ScanResult where
  packageEnd : UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let uppercase := input.uppercaseFlags.toList.map (· != 0)
  ⟨UInt64.ofNat (ParserProofs.JVMJDKPackageBoundary.packagePrefixLength uppercase)⟩

end ParserProofs.Runtime.JVMJDKPackageBoundary
