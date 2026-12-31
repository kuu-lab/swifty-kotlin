import Init

namespace ParserProofs.StaticPrimitiveBoxing

private def boxes : List (List UInt8) := [
  "int", "byte", "short", "uint", "ubyte", "ushort", "bool", "char", "float",
  "long", "long_nonnull", "ulong", "ulong_nonnull", "double", "double_nonnull"
].map fun carrier => ("__kk_box_" ++ carrier ++ "_static").toUTF8.data.toList

private def unboxes : List (List UInt8) := [
  "int", "bool", "long", "ulong", "float", "double", "double_nonnull", "char"
].map fun carrier => ("__kk_unbox_" ++ carrier ++ "_static").toUTF8.data.toList

def isBox (name : List UInt8) : Bool :=
  "__kk_box_".toUTF8.data.toList.isPrefixOf name && boxes.contains name

def isUnbox (name : List UInt8) : Bool :=
  "__kk_unbox_".toUTF8.data.toList.isPrefixOf name && unboxes.contains name

def isCarrier (name : List UInt8) : Bool := isBox name || isUnbox name

end ParserProofs.StaticPrimitiveBoxing
