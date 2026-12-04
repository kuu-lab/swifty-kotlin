import Std.Classes.Ord

set_option warningAsError true

namespace ParserProofs.AndroidXMLAttributeOrder

def bytes (text : String) : List UInt8 := text.toUTF8.data.toList

def xmlnsBytes : List UInt8 := bytes "xmlns"
def packageBytes : List UInt8 := bytes "package"
def androidNameBytes : List UInt8 := bytes "android:name"

def attributeRank (key : List UInt8) : Nat :=
  if xmlnsBytes.isPrefixOf key then 0
  else if key == packageBytes || key == androidNameBytes then 1
  else 2

def compareAttributeKeys (left right : List UInt8) : Ordering :=
  (compare (attributeRank left) (attributeRank right)).then (compare left right)

def attributeBefore (left right : List UInt8) : Bool :=
  compareAttributeKeys left right == .lt

theorem namespace_package_then_lexicographic_instance :
    attributeBefore (bytes "xmlns:android") (bytes "package") ∧
    attributeBefore (bytes "package") (bytes "android:name") = false ∧
    attributeBefore (bytes "android:name") (bytes "package") ∧
    attributeBefore (bytes "package") (bytes "z") := by native_decide

theorem unknown_keys_are_lexicographic_instance :
    attributeBefore (bytes "android:exported") (bytes "android:value") ∧
    attributeBefore (bytes "a") (bytes "b") ∧
    attributeBefore (bytes "b") (bytes "a") = false := by native_decide

theorem case_and_empty_key_boundaries_instance :
    attributeRank (bytes "XMLNS") = 2 ∧
    attributeRank (bytes "android:Name") = 2 ∧
    attributeBefore (bytes "") (bytes "a") ∧
    attributeBefore (bytes "a") (bytes "") = false := by native_decide

end ParserProofs.AndroidXMLAttributeOrder
