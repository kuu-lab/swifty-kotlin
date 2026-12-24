import ParserProofs.Runtime.SemaExpectActualRuntime
import ParserProofs.GeneratedEnumCodes
import ParserProofs.SemaExpectActual

namespace ParserProofs.Tests.ExpectActualTypeShape

open ParserProofs.ExpectActualTypeShape
open ParserProofs.GeneratedEnumCodes

private def u (value : Nat) : UInt64 := UInt64.ofNat value

private def node (tag nullability payload isSuspend contextCount receiverPresent parameterCount edgeStart childCount : Nat) :
    Array UInt64 :=
  #[u tag, u nullability, u payload, u isSuspend, u contextCount, u receiverPresent,
    u parameterCount, u edgeStart, u childCount]

private def encode
    (expectNodes expectEdges actualNodes actualEdges mappings nominalPairs : Array UInt64)
    (expectRoot actualRoot : Nat) : Array UInt64 :=
  #[u (expectNodes.size / nodeWidth), u (expectEdges.size / edgeWidth),
    u (actualNodes.size / nodeWidth), u (actualEdges.size / edgeWidth),
    u (mappings.size / 2), u (nominalPairs.size / 2), u expectRoot, u actualRoot]
    ++ expectNodes ++ expectEdges ++ actualNodes ++ actualEdges ++ mappings ++ nominalPairs

private def intNode : Array UInt64 := node primitiveTag 1 primitiveTypeInt 0 0 0 0 0 0
private def intNodeNonNull : Array UInt64 := node primitiveTag 0 primitiveTypeInt 0 0 0 0 0 0
private def typeParameter (symbol : Nat) : Array UInt64 := node typeParameterTag 0 symbol 0 0 0 0 0 0

-- Invalid edge spans must be rejected before traversing any claimed children.
set_option maxHeartbeats 20000 in
example : matchWords (encode
    (node classTag 0 0 0 0 0 0 0 (UInt64.size - 1)) #[] intNode #[] #[] #[] 0 0) = false := by
  decide +kernel

set_option maxHeartbeats 20000 in
example : matchWords (encode intNode #[]
    (node intersectionTag 0 0 0 0 0 0 (UInt64.size - 1) 1) #[] #[] #[] 0 0) = false := by
  decide +kernel

theorem nullablePrimitiveAndProjectionShapesMatchExactly :
    matchWords (encode intNode #[] intNode #[] #[] #[] 0 0) = true ∧
    matchWords (encode intNode #[] intNodeNonNull #[] #[] #[] 0 0) = false ∧
    matchWords (encode
      (node typeArgumentsTag 0 0 0 0 0 0 0 1 ++ typeParameter 10) #[0, 1]
      (node typeArgumentsTag 0 0 0 0 0 0 0 1 ++ typeParameter 20) #[0, 1]
      (#[u 10, u 20]) #[] 0 0) = true ∧
    matchWords (encode
      (node typeArgumentsTag 0 0 0 0 0 0 0 1 ++ typeParameter 10) #[0, 1]
      (node typeArgumentsTag 0 0 0 0 0 0 0 1 ++ typeParameter 20) #[1, 1]
      (#[u 10, u 20]) #[] 0 0) = false := by
  decide +kernel

private def functionNodes (suspend parameterSymbol : Nat) : Array UInt64 :=
  node functionTag 0 0 suspend 1 1 1 0 4
    ++ intNode ++ typeParameter parameterSymbol ++ intNodeNonNull ++ typeParameter parameterSymbol

private def functionEdges : Array UInt64 := #[0, 1, 0, 2, 0, 3, 0, 4]

theorem functionReceiverContextSuspendAndTypeParameterShapesMatch :
    matchWords (encode (functionNodes 1 10) functionEdges (functionNodes 1 20) functionEdges
      (#[u 10, u 20]) #[] 0 0) = true ∧
    matchWords (encode (functionNodes 1 10) functionEdges (functionNodes 0 20) functionEdges
      (#[u 10, u 20]) #[] 0 0) = false := by
  decide +kernel

private def kClassAndIntersectionNodes : Array UInt64 :=
  node intersectionTag 0 0 0 0 0 0 0 2
    ++ node kClassTag 0 0 0 0 0 0 2 1
    ++ typeParameter 10
    ++ intNode

private def kClassAndIntersectionEdges : Array UInt64 := #[0, 1, 0, 3, 0, 2]

theorem kClassAndIntersectionChildrenAreComparedRecursively :
    matchWords (encode kClassAndIntersectionNodes kClassAndIntersectionEdges
      (node intersectionTag 0 0 0 0 0 0 0 2
        ++ node kClassTag 0 0 0 0 0 0 2 1
        ++ typeParameter 20 ++ intNode)
      kClassAndIntersectionEdges (#[u 10, u 20]) #[] 0 0) = true ∧
    matchWords (encode kClassAndIntersectionNodes kClassAndIntersectionEdges
      (node intersectionTag 0 0 0 0 0 0 0 2
        ++ node kClassTag 1 0 0 0 0 0 2 1
        ++ typeParameter 20 ++ intNode)
      kClassAndIntersectionEdges (#[u 10, u 20]) #[] 0 0) = false := by
  decide +kernel

-- Generated transport retains the ordinary false decision for malformed shapes.
example : (ParserProofs.Runtime.ExpectActualTypeShape.run ⟨#[]⟩).matched = false := by decide
example : (ParserProofs.Runtime.ExpectActualTypeShape.run ⟨#[0xffffffffffffffff]⟩).matched = false := by decide
example : (ParserProofs.Runtime.ExpectActualTypeShape.run
    ⟨encode intNode #[] intNode #[] #[] #[] 0 0⟩).matched = true := by decide +kernel
example : (ParserProofs.Runtime.ExpectActualTypeShape.run
    ⟨encode intNode #[] intNodeNonNull #[] #[] #[] 0 0⟩).matched = false := by decide +kernel

end ParserProofs.Tests.ExpectActualTypeShape
