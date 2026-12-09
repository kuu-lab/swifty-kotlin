import ParserProofs.KClassSupertypes

namespace ParserProofs.Runtime.KClassSupertypes

open ParserProofs.KClassSupertypes

@[export kswiftk_lean_kclass_supertypes_joined]
def run (kindTag : UInt8) (strings : Array String) (classFlags : ByteArray) : String := Id.run do
  let kind := match kindTag with
    | 1 => Kind.enumClass
    | 2 => Kind.annotationClass
    | 3 => Kind.interface
    | _ => Kind.other
  let mut entries := #[]
  for i in [:classFlags.size] do
    let start := 2 + i * 3
    entries := entries.push {
      display := strings[start]!
      key := strings[start + 1]!
      enumPrefixCandidate := strings[start + 2]!
      isClass := classFlags[i]! != 0
    }
  return joined kind strings[0]! strings[1]! entries.toList

end ParserProofs.Runtime.KClassSupertypes
