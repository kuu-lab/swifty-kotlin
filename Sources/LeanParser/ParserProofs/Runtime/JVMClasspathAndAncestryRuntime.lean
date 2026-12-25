import ParserProofs.JVMNominalTypeValidationPlans

set_option warningAsError true

section

/- Original module: JVMJDKClasspathPlanningRuntime. -/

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

end

section

/- Original module: JVMJavaAncestry. -/

namespace ParserProofs.Runtime.JVMJavaAncestry

structure ScanInput where
  edges : Array UInt64
  nodeCount : UInt64

structure ScanResult where
  masks : Array UInt64

-- @describe word ParserProofs.Runtime.JVMJavaAncestry.run
def run (input : ScanInput) : ScanResult := Id.run do
  let count := input.nodeCount.toNat
  if count < 4 || input.edges.size % 2 != 0 then return ⟨#[]⟩
  let mut children : Array (List Nat) := Array.replicate count []
  for edge in [:input.edges.size / 2] do
    let parent := input.edges[2 * edge]!.toNat
    let child := input.edges[2 * edge + 1]!.toNat
    if parent >= count || child >= count then return ⟨#[]⟩
    children := children.set! parent (child :: children[parent]!)
  return ⟨ParserProofs.JVMJavaAncestry.classify children⟩

end ParserProofs.Runtime.JVMJavaAncestry

end
