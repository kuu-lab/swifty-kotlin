import ParserProofs.Runtime.IncrementalCachePlanningRuntime

namespace ParserProofs.Tests.DeclarationCacheKey

open ParserProofs.DeclarationCacheKey

private def key (refs : Array Dependency) : ByteArray :=
  material "dev".toUTF8 "main".toUTF8 "s".toUTF8 "b".toUTF8 refs

#guard key #[] == "7:decl-v13:dev4:main1:s1:b".toUTF8
#guard key #[⟨"z", some ByteArray.empty⟩, ⟨"abc", none⟩, ⟨"A", some "x".toUTF8⟩] ==
  "7:decl-v13:dev4:main1:s1:b3:A=x12:abc=external2:z=".toUTF8

-- Preserve host order even though the decomposed spelling begins with ASCII e.
#guard key #[⟨"z", none⟩, ⟨"e\u0301", some "x".toUTF8⟩] ==
  "7:decl-v13:dev4:main1:s1:b10:z=external5:e\u0301=x".toUTF8

private def decode (tail : List (List UInt8)) : Option ByteArray :=
  Runtime.DeclarationCacheKey.decode ⟨(CLIArguments.encodeInput
    (["dev", "main", "s", "b"].map CLIArguments.asciiBytes ++ tail)).toArray⟩

#guard decode [[97], [0]] == some (key #[⟨"a", none⟩])
#guard (decode [[97]]).isNone
#guard (decode [[97], [0, 1]]).isNone
#guard (decode [[97], [2]]).isNone

end ParserProofs.Tests.DeclarationCacheKey
