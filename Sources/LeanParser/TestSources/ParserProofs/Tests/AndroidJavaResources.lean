import ParserProofs.AndroidArchiveResources

namespace ParserProofs.Tests.AndroidJavaResources

open ParserProofs.AndroidJavaResources

private def bytes (text : String) : List UInt8 := text.toUTF8.toList

example : components (bytes "資料//é/🙂/") = [bytes "資料", bytes "é", bytes "🙂"] := by
  decide +kernel

example : isPackaged (bytes "資料/文..字/🙂.json") (bytes "資料/文..字/🙂.JSON") = true := by
  decide +kernel

example : isPackaged (bytes "資料/../🙂.json") (bytes "資料/../🙂.JSON") = false := by
  decide +kernel

end ParserProofs.Tests.AndroidJavaResources
