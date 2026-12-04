set_option warningAsError true

namespace ParserProofs.AnnotationMemberType

structure TypeNode where
  kind : Nat
  nullability : Nat
  projection : Nat
  parent : Nat
  fqOffset : Nat
  fqLength : Nat
  deriving Repr, DecidableEq

def fixedWidth : Nat := 9
def noParent : Nat := 65535

def uint16 (lo hi : UInt8) : Nat := lo.toNat + hi.toNat * 256

def parseNode (bytes : List UInt8) (offset : Nat) : TypeNode :=
  let byteAt n := (bytes.drop (offset + n)).headD 0
  ⟨(byteAt 0).toNat, (byteAt 1).toNat, (byteAt 2).toNat,
    uint16 (byteAt 3) (byteAt 4), uint16 (byteAt 5) (byteAt 6), uint16 (byteAt 7) (byteAt 8)⟩

def parseNodes (bytes : List UInt8) : Nat → List TypeNode
  | 0 => []
  | count + 1 =>
    parseNode bytes (count * fixedWidth) :: parseNodes bytes count

def fqBytes (bytes : List UInt8) (node : TypeNode) : List UInt8 :=
  (bytes.drop node.fqOffset).take node.fqLength

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList

def nonNull (node : TypeNode) : Bool := node.nullability == 0

def directChildren (nodes : List TypeNode) (parent : Nat) : List (Nat × TypeNode) :=
  nodes.zipIdx.filterMap fun (node, index) =>
    if node.parent == parent then some (index, node) else none

def isPrimitiveArrayName (fq : List UInt8) : Bool :=
  [utf8 "kotlin.IntArray", utf8 "kotlin.LongArray", utf8 "kotlin.ShortArray", utf8 "kotlin.ByteArray",
    utf8 "kotlin.BooleanArray", utf8 "kotlin.CharArray", utf8 "kotlin.FloatArray", utf8 "kotlin.DoubleArray",
    utf8 "kotlin.UIntArray", utf8 "kotlin.ULongArray", utf8 "kotlin.UShortArray", utf8 "kotlin.UByteArray"].contains fq

def validNode (bytes : List UInt8) (nodes : List TypeNode) (index : Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 =>
    match nodes.getD index ⟨7, 1, 0, noParent, 0, 0⟩ with
    | ⟨0, nullability, _, _, _, _⟩ => nullability == 0
    | ⟨1, nullability, _, _, _, _⟩ => nullability == 0
    | ⟨2, _, _, _, _, _⟩ => true
    | ⟨3, nullability, _, _, _, _⟩ => nullability == 0
    | ⟨4, nullability, _, _, _, _⟩ => nullability == 0
    | ⟨5, nullability, _, _, fqOffset, fqLength⟩ =>
      if nullability != 0 then false
      else
        let fq := (bytes.drop fqOffset).take fqLength
        if isPrimitiveArrayName fq then true
        else if fq == utf8 "kotlin.Array" then
          match directChildren nodes index with
          | [(childIndex, child)] =>
            child.projection == 1 && validNode bytes nodes childIndex fuel
          | _ => false
        else false
    | ⟨6, nullability, _, _, fqOffset, fqLength⟩ =>
      nullability == 0 && fqBytes bytes ⟨6, nullability, 0, noParent, fqOffset, fqLength⟩ == utf8 "kotlin.reflect.KClass"
    | _ => false

def isLegal (bytes : List UInt8) (nodeCount : Nat) : Bool :=
  let nodes := (parseNodes bytes nodeCount).reverse
  nodeCount > 0 && validNode bytes nodes 0 (nodeCount + 1)

theorem non_null_primitive_and_string_are_legal_instance :
    validNode [] [⟨0, 0, 0, noParent, 0, 0⟩] 0 1 = true ∧
    validNode [] [⟨1, 0, 0, noParent, 0, 0⟩] 0 1 = true ∧
    validNode [] [⟨0, 1, 0, noParent, 0, 0⟩] 0 1 = false ∧
    validNode [] [⟨1, 1, 0, noParent, 0, 0⟩] 0 1 = false := by native_decide

theorem kotlin_array_invariant_recurses_instance :
    let arrayName := utf8 "kotlin.Array"
    let arrayNode : TypeNode := ⟨5, 0, 0, noParent, 0, arrayName.length⟩
    let enumNode : TypeNode := ⟨3, 0, 1, 0, 0, 0⟩
    let projectedEnumNode : TypeNode := ⟨3, 0, 2, 0, 0, 0⟩
    validNode arrayName [arrayNode, enumNode] 0 2 = true ∧
    validNode arrayName [arrayNode, projectedEnumNode] 0 2 = false := by native_decide

theorem primitive_array_names_are_legal_instance :
    isPrimitiveArrayName (utf8 "kotlin.IntArray") = true ∧
    isPrimitiveArrayName (utf8 "kotlin.String") = false := by native_decide

end ParserProofs.AnnotationMemberType
