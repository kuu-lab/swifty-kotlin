import ParserProofs.GeneratedEnumCodes
import ParserProofs.Runtime.SemaExpectActualRuntime
import ParserProofs.TypeSAMSubtype
import SemaProofs.SemaExpectActual

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
end

section
section

/-! ## ErasedBridgeChecks -/

namespace ParserProofs.Tests.ErasedBridgeChecks

open ParserProofs.ErasedBridgeChecks

private def castNodes : List TypeNode :=
  [⟨1, .typeParam, false, 10, some 2⟩,
   ⟨2, .typeParam, true, 11, some 3⟩,
   ⟨3, .primitive, false, 0, none⟩,
   ⟨4, .typeParam, false, 12, some 5⟩,
   ⟨5, .typeParam, true, 12, some 5⟩,
   ⟨6, .other, false, 0, none⟩,
   ⟨7, .stringStruct, false, 0, none⟩]

example : argumentCastPlan castNodes 1 4 1 4 99 false = some ⟨3, 99, true⟩ := by decide
example : argumentCastPlan castNodes 6 4 1 4 99 false = some ⟨3, 99, false⟩ := by decide
example : argumentCastPlan castNodes 7 6 7 1 99 false = none := by decide
example : argumentCastPlan castNodes 7 6 7 1 99 true = some ⟨7, 3, true⟩ := by decide
example : argumentCastPlan castNodes 4 1 4 1 99 false = none := by decide

end ParserProofs.Tests.ErasedBridgeChecks

end

section

/-! ## FunctionTypeCallableReceiver -/

namespace ParserProofs

-- Basic acceptance and exact close positions.
#guard decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 2))
#guard decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrQuestion, ftcrDoubleColon] = (true, 2))

-- The scan requires both a function arrow and a top-level callable-reference separator.
#guard decide (ftcrScanWords [ftcrLParen, ftcrRParen, ftcrDoubleColon] = (false, 1))
#guard decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen] = (false, 2))
#guard decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, 0] = (false, 2))

-- A single nullable marker may intervene before `::`; a second one cannot.
#guard decide (ftcrScanWords [ftcrLParen, ftcrArrow, ftcrRParen, ftcrQuestion, ftcrQuestion, ftcrDoubleColon] = (false, 2))

-- Arrows hidden inside type arguments or braces are expression/type noise,
-- while an arrow after the nested type argument still marks a function type.
#guard decide (ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrRParen, ftcrDoubleColon] = (false, 4))
#guard decide (ftcrScanWords [ftcrLParen, ftcrLessThan, ftcrArrow, ftcrGreaterThan, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5))
#guard decide (ftcrScanWords [ftcrLParen, ftcrLBrace, ftcrArrow, ftcrRBrace, ftcrRParen, ftcrDoubleColon] = (false, 4))

-- Nested parentheses are part of the receiver candidate; the outer close is reported.
#guard decide (ftcrScanWords [ftcrLParen, ftcrLParen, 0, ftcrRParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (true, 5))

-- EOF and non-parenthesized starts cannot be function-type receivers.
#guard decide (ftcrScanWords [] = (false, 0))
#guard decide (ftcrScanWords [ftcrLParen, ftcrArrow] = (false, 2))
#guard decide (ftcrScanWords [0, ftcrLParen, ftcrArrow, ftcrRParen, ftcrDoubleColon] = (false, 0))

-- Stop-position precision for representative nested candidates.
theorem ftcr_close_position_nested :
    (ftcrScanWords [ftcrLParen, ftcrLParen, 0, ftcrRParen, ftcrArrow, ftcrRParen, ftcrDoubleColon]).2 = 5 := by
  decide

theorem ftcr_end_at_input_without_close :
    (ftcrScanWords [ftcrLParen, ftcrArrow, 0]).2 = 3 := by
  decide

end ParserProofs

end

section

/-! ## MangledTypeParameterIDs -/

namespace ParserProofs.Tests.MangledTypeParameterIDs

open ParserProofs.MangledTypeParameterIDs

private def bytes (text : String) : List UInt8 := text.toUTF8.toList
private def canonical (text : String) : String := String.fromUTF8! (canonicalizeBytes (bytes text)).toByteArray

example : canonical "" = "" := by decide +kernel
example : canonical "T0" = "T0" := by decide +kernel
example : canonical "T1/T2/T1" = "T0/T1/T0" := by decide +kernel
example : canonical "T-2,T2,T-2" = "T0,T1,T0" := by decide +kernel
example : canonical "T01,T1,T01" = "T0,T1,T0" := by decide +kernel
example : canonical "T" = "T" := by decide +kernel
example : canonical "T-" = "T-" := by decide +kernel
example : canonical "name9T12xT12" = "name9T0xT0" := by decide +kernel
example : canonical "TT7" = "TT0" := by decide +kernel

theorem repeated_idempotent_instance :
    canonicalizeBytes (canonicalizeBytes (bytes "T9,T-3,T01,T9")) =
      canonicalizeBytes (bytes "T9,T-3,T01,T9") := by
  decide +kernel

theorem untouched_bytes_order_instance :
    canonical "abcT7defT7ghi" = "abcT0defT0ghi" := by
  decide +kernel

theorem non_ascii_bytes_preserved :
    canonicalizeBytes (bytes "e\u0301T-2éT-2型T９") = bytes "e\u0301T0éT0型T９" := by
  decide +kernel

theorem short_repeated_id_can_expand :
    canonical "T10,T11,T12,T13,T14,T15,T16,T17,T18,T19,T9,T9" =
      "T0,T1,T2,T3,T4,T5,T6,T7,T8,T9,T10,T10" := by
  decide +kernel

end ParserProofs.Tests.MangledTypeParameterIDs

end

section

/-! ## NestedCallTypeContainment -/

namespace ParserProofs.Tests.NestedCallTypeContainment

open ParserProofs.NestedCallTypeContainment

private abbrev Reads := Array (Nat × Option Nat)

private def recordNode (shape : Nat → Node) (type : Nat) : StateM Reads Node := do
  modify (·.push (type, none))
  return shape type

private def recordChild (edge : Nat → Nat → Option Nat) (type index : Nat) :
    StateM Reads (Option Nat) := do
  modify (·.push (type, some index))
  return edge type index

private def wideShape (type : Nat) : Node :=
  if type == 0 then ⟨.other, 10000⟩ else ⟨.nothing, 0⟩

private def wideEdge (_type index : Nat) : Option Nat :=
  if index == 0 then none else some 1

example :
    Id.run ((contains (recordNode wideShape) (recordChild wideEdge) .nothing (budget 0) 0).run #[]) ==
      (true, #[(0, none), (0, some 0), (0, some 1), (1, none)]) := by decide +kernel

example :
    Id.run ((contains (recordNode wideShape) (recordChild wideEdge) .nothing (budget 7) 0).run #[]) ==
      (false, #[(0, none)]) := by decide

example :
    Id.run ((contains (recordNode wideShape) (recordChild wideEdge) .nothing (budget 8) 0).run #[]) ==
      (false, #[]) := by decide

end ParserProofs.Tests.NestedCallTypeContainment

end
end
