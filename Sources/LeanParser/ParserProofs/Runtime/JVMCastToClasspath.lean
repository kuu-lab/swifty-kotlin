import ParserProofs.JVMNominalTypeValidationPlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
-- Sections preserve the source modules' local opens.

section
namespace ParserProofs.Runtime.JVMCastSelection

open ParserProofs.JVMTypeCheckSelection

structure DecisionResult where
  route : CastRoute
  inlineOperation : UInt8

-- @describe scalar ParserProofs.Runtime.JVMCastSelection.run
def run (input : CastFacts) : DecisionResult :=
  ⟨decideCast input, castInlineOperation input⟩

end ParserProofs.Runtime.JVMCastSelection
end

section
namespace ParserProofs.Runtime.JVMInstanceCheckSelection

open ParserProofs.JVMTypeCheckSelection

structure DecisionResult where
  route : InstanceCheckRoute
  nullIsInstance : Bool

-- @describe scalar ParserProofs.Runtime.JVMInstanceCheckSelection.run
def run (input : InstanceCheckFacts) : DecisionResult :=
  ⟨decideInstanceCheck input, instanceNullIsInstance input⟩

end ParserProofs.Runtime.JVMInstanceCheckSelection
end

section
namespace ParserProofs.Runtime.JVMVarargElementSelection

open ParserProofs.JVMVarargElement

structure Input where
  hasBinding : Bool
  hasSignature : Bool
  varargIndexInBounds : Bool
  isVararg : Bool
  parameterTypeInBounds : Bool
  substitutionState : SubstitutionState

structure Result where
  action : ElementAction

-- @describe scalar ParserProofs.Runtime.JVMVarargElementSelection.run
def run (input : Input) : Result :=
  let facts : SelectionFacts := {
    hasBinding := input.hasBinding
    hasSignature := input.hasSignature
    varargIndexInBounds := input.varargIndexInBounds
    isVararg := input.isVararg
    parameterTypeInBounds := input.parameterTypeInBounds
  }
  ⟨selectAction facts input.substitutionState⟩

end ParserProofs.Runtime.JVMVarargElementSelection
end

section
namespace ParserProofs.Runtime.JVMVarargSpreadPlan

open ParserProofs.JVMVarargElement

structure Input where
  spread : Bool
  componentIsReference : Bool

structure Result where
  copyArray : Bool

-- @describe scalar ParserProofs.Runtime.JVMVarargSpreadPlan.run
def run (input : Input) : Result :=
  let representation : ArrayRepresentation :=
    if input.componentIsReference then .reference else .primitive
  ⟨spreadNeedsCopy input.spread representation⟩

end ParserProofs.Runtime.JVMVarargSpreadPlan
end

section
/-
Byte-array @JvmRecord validation planning for the generated word binding.
-/

namespace ParserProofs.Runtime.JvmRecordValidation

structure ScanInput where
  bytes : ByteArray
  paramCount : UInt64
  superCount : UInt64
  propertyCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.JvmRecordValidation.run
def run (input : ScanInput) : ScanResult :=
  let plan := ParserProofs.JvmRecordValidation.diagnostics
    input.bytes.toList input.paramCount.toNat input.superCount.toNat input.propertyCount.toNat
  let diagnosticCount := plan.length / 2
  ⟨((UInt64.ofNat diagnosticCount) :: plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.JvmRecordValidation
end
end

section
section

/- Original module: JVMJDKClasspathPlanningRuntime. -/

namespace ParserProofs.Runtime.JVMJDKImportSelection

structure ScanInput where
  bytes : ByteArray
  pathLength : UInt64

-- @describe word ParserProofs.Runtime.JVMJDKImportSelection.run
def run (input : ScanInput) : ParserProofs.JVMJDKImportSelection.Selection :=
  let pathEnd := input.pathLength.toNat
  let path := (String.fromUTF8? (input.bytes.extract 0 pathEnd)).getD ""
  let packagePath := (String.fromUTF8? (input.bytes.extract pathEnd input.bytes.size)).getD ""
  ParserProofs.JVMJDKImportSelection.select path packagePath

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
end
