import ParserProofs.ManifestWrap

namespace ParserProofs.Tests

open ParserProofs

def bytes (s : String) : List Nat := s.toList.map Char.toNat

-- no main: version header + empty line only.
example : mwManifest [] false = bytes "Manifest-Version: 1.0\r\n" ++ [13, 10] := by native_decide

-- short main-class line fits in one line.
example : mwManifest (bytes "Main-Class: A") true =
    bytes "Manifest-Version: 1.0\r\n" ++ bytes "Main-Class: A" ++ [13, 10, 13, 10] := by native_decide

-- exactly 70 content bytes: single line, no continuation.
example : mwManifest (List.replicate 70 65) true =
    bytes "Manifest-Version: 1.0\r\n" ++ List.replicate 70 65 ++ [13, 10, 13, 10] := by native_decide

-- 71 bytes wraps: first line 70, continuation space + 1 byte.
example : mwManifest (List.replicate 71 65) true =
    bytes "Manifest-Version: 1.0\r\n" ++ List.replicate 70 65 ++ [13, 10, 32, 65, 13, 10, 13, 10] := by native_decide

-- roundtrip: unwrap of the wrapped body recovers the content.
example : mwUnwrap (mwWrapAux 71 (List.replicate 71 65) 0) false = List.replicate 71 65 := by native_decide

-- roundtrip over multiple continuation lines (200 bytes).
example : mwUnwrap (mwWrapAux 200 (List.replicate 200 66) 0) false = List.replicate 200 66 := by native_decide

-- roundtrip with varied bytes incl multibyte UTF-8 fragments.
example : mwUnwrap (mwWrapAux 150 (List.range 150) 0) false = List.range 150 := by native_decide

-- physical line length limit: every emitted line ≤ 72 bytes incl CRLF.
def linesWithinLimit : List Nat → Nat → Bool
  | [], _ => true
  | 13 :: 10 :: rest, n => n + 2 ≤ 72 && linesWithinLimit rest 0
  | _ :: rest, n => linesWithinLimit rest (n + 1)

example : linesWithinLimit (mwWrapAux 300 (List.replicate 300 67) 0) 0 = true := by native_decide

-- empty main line content with hasMain produces just the final CRLF.
example : mwManifest [] true = bytes "Manifest-Version: 1.0\r\n" ++ [13, 10] := by native_decide

end ParserProofs.Tests
