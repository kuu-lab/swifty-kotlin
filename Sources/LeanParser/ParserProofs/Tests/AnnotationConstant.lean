import ParserProofs.Runtime.AnnotationConstantFFI

set_option warningAsError true

namespace ParserProofs.Tests.AnnotationConstant

open ParserProofs.AnnotationConstant
open ParserProofs.Runtime.AnnotationConstantFFI (decodeNode)

private def evaluate (node : Node) : Bool :=
  Id.run (isConstant (fun _ => pure node) (fun _ _ => pure 0) 0)

example : evaluate .folded = true := by native_decide
example : evaluate (.nameRef .field .enumClass) = true := by native_decide
example : evaluate (.nameRef .field .object) = false := by native_decide
example : evaluate (.nameRef .other .enumClass) = false := by native_decide
example : evaluate (.call .field .enumClass .other .other false false 0) = true := by native_decide
example : evaluate (.call .field .enumClass .other .other false false 1) = false := by native_decide

example : [SymbolKind.classType, .interface, .object, .enumClass, .annotationClass, .typeAlias].all
    (fun kind => evaluate (.callableRef true kind)) = true := by native_decide
example : evaluate (.callableRef false .classType) = false := by native_decide
example : evaluate (.callableRef true .field) = false := by native_decide

example : evaluate (.call .other .other .other .other true true 0) = true := by native_decide
example : evaluate (.call .other .other .other .other false true 0) = false := by native_decide
example : evaluate (.call .other .other .other .other true false 0) = false := by native_decide
example : evaluate (.call .other .other .constructor .annotationClass false false 0) = true := by native_decide
example : evaluate (.call .other .other .constructor .classType false false 0) = false := by native_decide
example : evaluate (.call .other .other .other .annotationClass false false 0) = false := by native_decide

private def nested (leaf : Node) : Bool :=
  Id.run (isConstant
    (fun id => pure (match id with
      | 0 => .call .other .other .constructor .annotationClass false false 1
      | 1 => .call .other .other .other .other true true 1
      | _ => leaf))
    (fun id _ => pure (id + 1)) 0)

example : nested (.callableRef true .typeAlias) = true := by native_decide
example : nested .invalid = false := by native_decide

private def depthTrace (leaf : UInt32) : Bool × Nat :=
  (isConstant (m := StateM Nat)
    (fun id => do
      modify (· + 1)
      return if id == leaf then .folded
        else .call .other .other .constructor .annotationClass false false 1)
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
        | 0 => .call .other .other .constructor .annotationClass false false 3
        | 1 => first
        | 2 => .invalid
        | _ => .folded)
    (fun id index => do
      modify (· ++ [.argument id index])
      return UInt32.ofNat (index + 1)) 0).run []

example : shortCircuit .invalid = (false, [.node 0, .argument 0 0, .node 1]) := by native_decide
example : shortCircuit .folded =
    (false, [.node 0, .argument 0 0, .node 1, .argument 0 1, .node 2]) := by native_decide

example : evaluate (decodeNode 0x1000803) = true := by native_decide
example : evaluate (decodeNode 0x00006102) = true := by native_decide
example : evaluate (decodeNode 0x00720004) = true := by native_decide
example : evaluate (decodeNode 0x03000004) = true := by native_decide

end ParserProofs.Tests.AnnotationConstant
