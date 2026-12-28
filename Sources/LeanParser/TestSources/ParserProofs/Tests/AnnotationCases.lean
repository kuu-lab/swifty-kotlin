import ParserProofs.Runtime.AnnotationRuntime
import ParserProofs.Annotation
import ParserProofs.AnnotationApplicationAndPolicy
import ParserProofs.Runtime.AnnotationApplicationAndPolicyRuntime
import ParserProofs.Runtime.JVMAnnotationsReifiedRuntime

section

/- Original module: AnnotationConstant. -/

set_option warningAsError true

namespace ParserProofs.Tests.AnnotationConstant

open ParserProofs.AnnotationConstant
open ParserProofs.Runtime.AnnotationConstantFFI (decodeNode)
open ParserProofs.GeneratedEnumCodes

private def evaluate (node : Node) : Bool :=
  Id.run (isConstant (fun _ => pure node) (fun _ _ => pure 0) 0)

example : evaluate .folded = true := by decide
example : evaluate (.nameRef annotationSymbolKindField annotationSymbolKindEnumClass) = true := by decide
example : evaluate (.nameRef annotationSymbolKindField annotationSymbolKindObject) = false := by decide
example : evaluate (.nameRef annotationSymbolKindOther annotationSymbolKindEnumClass) = false := by decide
example : evaluate (.call annotationSymbolKindField annotationSymbolKindEnumClass annotationSymbolKindOther annotationSymbolKindOther false false 0) = true := by decide
example : evaluate (.call annotationSymbolKindField annotationSymbolKindEnumClass annotationSymbolKindOther annotationSymbolKindOther false false 1) = false := by decide

example : [annotationSymbolKindClass, annotationSymbolKindInterface, annotationSymbolKindObject,
    annotationSymbolKindEnumClass, annotationSymbolKindAnnotationClass, annotationSymbolKindTypeAlias].all
    (fun kind => evaluate (.callableRef true kind)) = true := by decide
example : evaluate (.callableRef false annotationSymbolKindClass) = false := by decide
example : evaluate (.callableRef true annotationSymbolKindField) = false := by decide

example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther true true 0) = true := by decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther false true 0) = false := by decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther true false 0) = false := by decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindAnnotationClass false false 0) = true := by decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindClass false false 0) = false := by decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindAnnotationClass false false 0) = false := by decide

private def nested (leaf : Node) : Bool :=
  Id.run (isConstant
    (fun id => pure (match id with
      | 0 => .call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindAnnotationClass false false 1
      | 1 => .call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther true true 1
      | _ => leaf))
    (fun id _ => pure (id + 1)) 0)

example : nested (.callableRef true annotationSymbolKindTypeAlias) = true := by decide
example : nested .invalid = false := by decide

private def depthTrace (leaf : UInt32) : Bool × Nat :=
  (isConstant (m := StateM Nat)
    (fun id => do
      modify (· + 1)
      return if id == leaf then .folded
        else .call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindAnnotationClass false false 1)
    (fun id _ => pure (id + 1)) 0).run 0

example : depthTrace 63 = (true, 64) := by decide +kernel
example : depthTrace 64 = (false, 64) := by decide +kernel

private inductive Read where
  | node (id : UInt32)
  | argument (id : UInt32) (ordinal : Nat)
  deriving DecidableEq

private def shortCircuit (first : Node) : Bool × List Read :=
  (isConstant (m := StateM (List Read))
    (fun id => do
      modify (· ++ [.node id])
      return match id with
        | 0 => .call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindAnnotationClass false false 3
        | 1 => first
        | 2 => .invalid
        | _ => .folded)
    (fun id index => do
      modify (· ++ [.argument id index])
      return UInt32.ofNat (index + 1)) 0).run []

example : shortCircuit .invalid = (false, [.node 0, .argument 0 0, .node 1]) := by decide
example : shortCircuit .folded =
    (false, [.node 0, .argument 0 0, .node 1, .argument 0 1, .node 2]) := by decide

example : evaluate (decodeNode (UInt64.ofNat (
    annotationNodeShapeCallableRef + annotationSymbolKindTypeAlias * 2^8 + 2^24))) = true := by decide
example : evaluate (decodeNode (UInt64.ofNat (
    annotationNodeShapeNameRef + annotationSymbolKindField * 2^8 + annotationSymbolKindEnumClass * 2^12))) = true := by decide
example : evaluate (decodeNode (UInt64.ofNat (
    annotationNodeShapeCall + annotationSymbolKindConstructor * 2^16 + annotationSymbolKindAnnotationClass * 2^20))) = true := by decide
example : evaluate (decodeNode (UInt64.ofNat (annotationNodeShapeCall + 2^24 + 2^25))) = true := by decide

end ParserProofs.Tests.AnnotationConstant

end

section

/- Original module: AnnotationMemberToSymbol. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.AnnotationMemberType

open ParserProofs.AnnotationMemberType
open ParserProofs.GeneratedEnumCodes

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList
private def u16le (value : Nat) : List UInt8 :=
  [UInt8.ofNat (value % 256), UInt8.ofNat (value / 256)]
private def encodeNode (node : TypeNode) : List UInt8 :=
  [UInt8.ofNat node.kind, UInt8.ofNat node.nullability, UInt8.ofNat node.projection]
    ++ u16le node.parent ++ u16le node.fqOffset ++ u16le node.fqLength

private def enumText := "sample.Direction"
private def arrayText := "kotlin.Array"
private def enumFq := utf8 enumText
private def arrayFq := utf8 arrayText
private def arrayEnumStrings := arrayFq ++ enumFq
private def shiftedArrayNode : TypeNode := ⟨annotationMemberTypeNodeKindClass, nullabilityNonNull, 0, noParent, 2 * fixedWidth, arrayFq.length⟩
private def shiftedEnumNode : TypeNode := ⟨annotationMemberTypeNodeKindEnumClass, nullabilityNonNull, 1, 0, 2 * fixedWidth + arrayFq.length, enumFq.length⟩
private def arrayEnumBytes := encodeNode shiftedArrayNode ++ encodeNode shiftedEnumNode ++ arrayEnumStrings

example : isLegal arrayEnumBytes 2 = true := by decide +kernel

end ParserProofs.Tests.AnnotationMemberType
end

section
namespace ParserProofs.Tests.AnnotationRetention

open ParserProofs.AnnotationRetention

private def words (text : String) : Spelling :=
  text.toList.map fun char => if char == ' ' then char.val ||| 0x400000 else char.val

private def importEntry (entry alias : String) : EntryImport :=
  ⟨words alias, ["kotlin", "annotation", "AnnotationRetention", entry].map words⟩

example : decide (words "value = (( SourceOnly ))")
    [importEntry "SOURCE" "SourceOnly"] =
      ⟨.runtime, 7, some "kotlin.annotation.AnnotationRetention.SOURCE"⟩ := by decide

example : decide (words "((AnnotationRetention.RUNTIME))")
    [importEntry "BINARY" "RUNTIME"] = ⟨.runtime, 0, none⟩ := by decide

example : decide (words "Flag")
    [importEntry "UNKNOWN" "Flag", importEntry "BINARY" "Flag"] =
      ⟨.runtime, 0, none⟩ := by decide

example : decide (words "(BINARY)(SOURCE)") [] = ⟨.runtime, 0, none⟩ := by decide

example : decide (words "==value= ((.AnnotationRetention..BINARY.))") [] =
    ⟨.binary, 1, none⟩ := by decide

end ParserProofs.Tests.AnnotationRetention
end

section
namespace ParserProofs.Tests.AnnotationSymbolResolution

open ParserProofs.AnnotationSymbolResolution

private def trace (qualified global : Bool) (hits : List Probe) : Option Nat × List Probe :=
  let search : Search (StateM (List Probe)) Nat := {
    packageDepth := 1
    ownerCount := 2
    importCount := 2
    qualified
    allowGlobalShortName := global
    ownerDepth := fun index => pure (if index == 0 then 3 else 2)
    importHeader := fun index => pure { matchesName := true, isWildcard := index == 0 }
    defaultImportCount := fun _ => pure 2
    lookup := fun probe => do
      let prior ← get
      set (prior ++ [probe])
      return if hits.contains probe then some prior.length else none
  }
  (resolve search).run []

example :
    trace false true [.lexical 0 2, .lexical 1 2, .samePackage] =
      (some 1, [.lexical 0 3, .lexical 0 2]) := by decide +kernel

example :
    trace true true [.absolute, .defaultImport 0, .globalShortName] =
      (some 6, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1,
        .samePackage, .qualifiedWildcardMember 0, .absolute]) := by decide +kernel

example :
    trace false true [.defaultImport 1, .globalShortName] =
      (some 10, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1, .samePackage,
        .explicitImport 0, .importedMember 0, .explicitImport 1, .importedMember 1,
        .defaultImport 0, .defaultImport 1]) := by decide +kernel

example :
    trace false false [.globalShortName] =
      (none, [.lexical 0 3, .lexical 0 2, .lexical 1 2, .explicitImport 1, .samePackage,
        .explicitImport 0, .importedMember 0, .explicitImport 1, .importedMember 1,
        .defaultImport 0, .defaultImport 1]) := by decide +kernel

end ParserProofs.Tests.AnnotationSymbolResolution
end

end

section

/- Original module: AnnotationOptInDiagnosticMarkers. -/

namespace ParserProofs.Tests.AnnotationOptInDiagnosticMarkers

open ParserProofs.AnnotationOptInDiagnosticMarkers

example : choose #[0, 1, 2, 1, 0] 3 = #[2] := by exact optedIn_markers_are_omitted_instance

example : choose #[7, 2, 7, 3, 2] 5 = #[7, 2, 3] := by exact first_required_occurrence_wins_in_input_order_instance

example : choose #[1, 2] 3 = #[] := by exact malformed_input_has_no_plan_instance

end ParserProofs.Tests.AnnotationOptInDiagnosticMarkers

end

section

/- Original module: AnnotationRepeatability. -/

namespace ParserProofs.Tests.AnnotationRepeatability

open ParserProofs.Runtime

example : (AnnotationDuplicateUses.run ⟨#[]⟩).duplicates = #[] := by decide +kernel

example :
    (AnnotationDuplicateUses.run ⟨#[10, 1, 20, 1, 10, 2, 20, 1, 10, 1, 10, 1, 10, 2]⟩).duplicates
      = #[0, 0, 0, 1, 1, 1, 1] := by native_decide

example : (AnnotationRepeatability.run ⟨false, false⟩).reject = true := by decide
example : (AnnotationRepeatability.run ⟨true, false⟩).reject = false := by decide
example : (AnnotationRepeatability.run ⟨false, true⟩).reject = false := by decide
example : (AnnotationRepeatability.run ⟨true, true⟩).reject = false := by decide

end ParserProofs.Tests.AnnotationRepeatability

end

section

/- Original module: JVMAnnotationProxyOrderWordPlan. -/

set_option warningAsError true

namespace ParserProofs.Tests.JVMAnnotationProxyOrderWordPlan

open ParserProofs.Runtime.JVMAnnotationProxyOrder

#guard (run ⟨#[0]⟩).valid && (run ⟨#[0]⟩).order.isEmpty
-- Required members follow defaults in declaration order. "Aa" and "BB" hash to the same bucket.
#guard (run ⟨#[5, 0, 3, 65, 97, 0, 3, 66, 66, 1]⟩).order == #[1, 3, 4, 0, 2]
#guard (run ⟨#[1, 2, 65535]⟩).valid
#guard (run ⟨#[1, 3, 55357, 56960]⟩).order == #[0]
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[2, 0]⟩).valid
#guard !(run ⟨#[1, 3, 65]⟩).valid
#guard !(run ⟨#[1, 2, 65536]⟩).valid
#guard !(run ⟨#[1, 18446744073709551615]⟩).valid
#guard !(run ⟨#[1, 0, 0]⟩).valid

end ParserProofs.Tests.JVMAnnotationProxyOrderWordPlan

namespace ParserProofs.Tests.JVMAnnotationValue

open ParserProofs.JVMAnnotationValue

private def fixture (bytes : Array UInt8) : ByteInput :=
  ⟨bytes.size, fun index => bytes[index]!⟩

private def nest (header : Array UInt8) (depth : Nat) (leaf : Array UInt8) : Array UInt8 :=
  (List.replicate depth header).foldr (· ++ ·) leaf

example : (scan (fixture (nest #[91, 0, 1] 63 #[91, 0, 0])) false).isSome = true := by native_decide
example : scan (fixture (nest #[91, 0, 1] 64 #[91, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) false = none := by native_decide
example : scan (fixture (nest #[91, 0, 1] 63 #[64, 0, 1, 0, 0])) true =
    some ⟨194, #[]⟩ := by native_decide
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0, 3]) false =
    some ⟨16, #[⟨.annotation, 1, 1, 0⟩, ⟨.array, 2, 0, 2⟩,
      ⟨.constant, 258, 0, 0⟩, ⟨.string, 3, 0, 0⟩]⟩ := by decide +kernel
example : scan (fixture #[64, 0, 1, 0, 1, 0, 2, 91, 0, 2, 73, 1, 2, 115, 0]) true =
    none := by decide +kernel

end ParserProofs.Tests.JVMAnnotationValue

end

section
namespace ParserProofs.Tests.AnnotationCoreHelpers
open ParserProofs.AnnotationMemberType
open ParserProofs.GeneratedEnumCodes

private def kclass := "kotlin.reflect.KClass".toUTF8.toList
private def interfaceNode : TypeNode :=
  ⟨annotationMemberTypeNodeKindInterface, nullabilityNonNull, 255, 33, 2, kclass.length⟩
#guard validNode ([1, 2] ++ kclass ++ [3]) [interfaceNode] 0 1
#guard !(validNode ([1, 2] ++ kclass ++ [3]) [{interfaceNode with fqLength := kclass.length - 1}] 0 1)
#guard !(validNode ([1, 2] ++ kclass ++ [3]) [{interfaceNode with nullability := nullabilityNullable}] 0 1)

private def scan (s : String) (legacy : UInt64) :=
  (ParserProofs.Runtime.AnnotationStringLiteral.run ⟨s.toUTF8, legacy⟩).words
#guard scan "$$\"\"\"\"\"\"" 0 == #[1,1,5,5]
#guard scan "$$\"\"\"$$\"\"\"" 1 == #[1,1,5,5]
#guard scan "$$\"$$\"" 1 == #[1,0,3,3]
#guard scan "$\"\"$\"" 1 == #[1,0,3,3]
#guard scan "$$$" 0 == #[0,0,0,0]
#guard scan "$'é'" 0 == #[1,0,2,4]
#guard scan "$$$\"" 1 == #[0,0,0,0]
end ParserProofs.Tests.AnnotationCoreHelpers
end

section
namespace ParserProofs.Tests.JVMRepeatableAnnotationWire

private def repeatableWords (values : Array UInt64) : UInt8 × UInt8 × UInt64 × Array UInt64 :=
  let result := ParserProofs.Runtime.JVMRepeatableAnnotations.run ⟨values⟩
  (result.valid, result.error, result.errorDescriptor, result.items)

#guard repeatableWords #[0,0] == (1,0,0,#[])
#guard repeatableWords #[5,1,2,1,2,1,3,10,20,0] == (1,0,0,#[1,3,0,2,4,1,2,1,3])
#guard repeatableWords #[4,1,2,1,3,3,10,0,0] == (1,0,0,#[1,2,0,2,0,1,0,3])
#guard repeatableWords #[3,1,2,1,2,2,0] == (1,2,1,#[])
#guard repeatableWords #[3,2,1,1,2,2,0] == (1,2,1,#[])
#guard repeatableWords #[2,1,1,1,1] == (1,2,1,#[])
#guard repeatableWords #[4,3,3,1,1,3,0,0,0] == (1,1,3,#[])
#guard repeatableWords #[2,1,2,2,2,0] == (1,0,0,#[0,0,0,1])
#guard repeatableWords #[1,0,1,0] == (0,0,0,#[])
#guard repeatableWords #[1,2,1,0] == (0,0,0,#[])
#guard repeatableWords #[2,1,1,1] == (0,0,0,#[])
#guard repeatableWords #[0,0,0] == (0,0,0,#[])

end ParserProofs.Tests.JVMRepeatableAnnotationWire
end
