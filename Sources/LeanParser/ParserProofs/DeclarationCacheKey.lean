import ParserProofs.Hashing

namespace ParserProofs.DeclarationCacheKey

structure Dependency where
  name : String
  signature : Option ByteArray

/-- ASCII names compare identically in Lean and Swift. When any name is
    non-ASCII, the host supplies Swift comparison order for the entire set;
    never normalize the spelling used as key material. -/
def material (environment id signature body : ByteArray)
    (dependencies : Array Dependency) : ByteArray :=
  let ordered := if dependencies.all (fun d => d.name.utf8ByteSize == d.name.length)
    then dependencies.qsort (fun a b => a.name < b.name)
    else dependencies
  let header := ContentAddressedKey.encode #["decl-v1".toUTF8, environment, id, signature, body]
  ordered.foldl (fun acc dep =>
    ContentAddressedKey.appendPart acc
      ((dep.name.toUTF8.push 61) ++ dep.signature.getD "external".toUTF8)) header

end ParserProofs.DeclarationCacheKey
