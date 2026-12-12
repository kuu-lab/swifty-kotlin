import ParserProofs.Runtime.AnnotationRuntime

set_option warningAsError true

namespace ParserProofs.Tests.AnnotationConstant

open ParserProofs.AnnotationConstant
open ParserProofs.Runtime.AnnotationConstantFFI (decodeNode)
open ParserProofs.GeneratedEnumCodes

private def evaluate (node : Node) : Bool :=
  Id.run (isConstant (fun _ => pure node) (fun _ _ => pure 0) 0)

example : evaluate .folded = true := by native_decide
example : evaluate (.nameRef annotationSymbolKindField annotationSymbolKindEnumClass) = true := by native_decide
example : evaluate (.nameRef annotationSymbolKindField annotationSymbolKindObject) = false := by native_decide
example : evaluate (.nameRef annotationSymbolKindOther annotationSymbolKindEnumClass) = false := by native_decide
example : evaluate (.call annotationSymbolKindField annotationSymbolKindEnumClass annotationSymbolKindOther annotationSymbolKindOther false false 0) = true := by native_decide
example : evaluate (.call annotationSymbolKindField annotationSymbolKindEnumClass annotationSymbolKindOther annotationSymbolKindOther false false 1) = false := by native_decide

example : [annotationSymbolKindClass, annotationSymbolKindInterface, annotationSymbolKindObject,
    annotationSymbolKindEnumClass, annotationSymbolKindAnnotationClass, annotationSymbolKindTypeAlias].all
    (fun kind => evaluate (.callableRef true kind)) = true := by native_decide
example : evaluate (.callableRef false annotationSymbolKindClass) = false := by native_decide
example : evaluate (.callableRef true annotationSymbolKindField) = false := by native_decide

example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther true true 0) = true := by native_decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther false true 0) = false := by native_decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther true false 0) = false := by native_decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindAnnotationClass false false 0) = true := by native_decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindClass false false 0) = false := by native_decide
example : evaluate (.call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindAnnotationClass false false 0) = false := by native_decide

private def nested (leaf : Node) : Bool :=
  Id.run (isConstant
    (fun id => pure (match id with
      | 0 => .call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindAnnotationClass false false 1
      | 1 => .call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindOther true true 1
      | _ => leaf))
    (fun id _ => pure (id + 1)) 0)

example : nested (.callableRef true annotationSymbolKindTypeAlias) = true := by native_decide
example : nested .invalid = false := by native_decide

private def depthTrace (leaf : UInt32) : Bool × Nat :=
  (isConstant (m := StateM Nat)
    (fun id => do
      modify (· + 1)
      return if id == leaf then .folded
        else .call annotationSymbolKindOther annotationSymbolKindOther annotationSymbolKindConstructor annotationSymbolKindAnnotationClass false false 1)
    (fun id _ => pure (id + 1)) 0).run 0

example : depthTrace 63 = (true, 64) := by native_decide
example : depthTrace 64 = (false, 64) := by native_decide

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

example : shortCircuit .invalid = (false, [.node 0, .argument 0 0, .node 1]) := by native_decide
example : shortCircuit .folded =
    (false, [.node 0, .argument 0 0, .node 1, .argument 0 1, .node 2]) := by native_decide

example : evaluate (decodeNode (UInt64.ofNat (
    annotationNodeShapeCallableRef + annotationSymbolKindTypeAlias * 2^8 + 2^24))) = true := by native_decide
example : evaluate (decodeNode (UInt64.ofNat (
    annotationNodeShapeNameRef + annotationSymbolKindField * 2^8 + annotationSymbolKindEnumClass * 2^12))) = true := by native_decide
example : evaluate (decodeNode (UInt64.ofNat (
    annotationNodeShapeCall + annotationSymbolKindConstructor * 2^16 + annotationSymbolKindAnnotationClass * 2^20))) = true := by native_decide
example : evaluate (decodeNode (UInt64.ofNat (annotationNodeShapeCall + 2^24 + 2^25))) = true := by native_decide

end ParserProofs.Tests.AnnotationConstant
