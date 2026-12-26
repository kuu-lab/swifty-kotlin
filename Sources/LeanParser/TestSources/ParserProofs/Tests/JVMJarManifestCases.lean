import ParserProofs.Runtime.JVMConstantToRaw
import ParserProofs.ArchivePackagingPlans

section

/-! ## JVMJarRecords -/

namespace ParserProofs.Tests.JVMJarRecords

open ParserProofs.JVMJarRecords
open ParserProofs.Runtime.JVMJarRecords (run)

example : endRecord 0 0 0 =
    [0x50, 0x4b, 5, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] := by decide

example : (layoutFrom 0 0 [] [⟨1, 5, 3⟩, ⟨2, 0, 9⟩]).placements =
    [(⟨1, 5, 3⟩, 0), (⟨2, 0, 9⟩, 38)] := by decide

example : (run ⟨#[0xffffffff, 0xffffffff - 30 - 0xffff, 0xffff]⟩).fits = true := by decide +kernel
example : (run ⟨#[0xffffffff, 0xffffffff - 30 - 0xffff + 1, 0xffff]⟩).fits = false := by decide +kernel
example : (run ⟨#[0, 0x100000000, 0]⟩).fits = false := by decide +kernel
example : (run ⟨#[0, 0, 0x10000]⟩).fits = false := by decide +kernel

-- No length word; ten words per combined local/central pair and three for EOCD.
#guard (run ⟨#[]⟩).packedRecords == #[0x6054b50,0,0]
#guard
  let r := run ⟨#[0x12345678,5,3,0xabcdef01,9,7]⟩
  r.fits && r.packedRecords == #[
    0x800001404034b50, 0x5678002100000000, 0x5000000051234, 0x4b50000000030000,
    0x800001400140201, 0x5678002100000000, 0x5000000051234, 0x30000,
    0x0, 0x0, 0x800001404034b50, 0xef01002100000000,
    0x900000009abcd, 0x4b50000000070000, 0x800001400140201, 0xef01002100000000,
    0x900000009abcd, 0x70000, 0x0, 0x26,
    0x6054b50, 0x6600020002, 0x54]
#guard
  let r := run ⟨#[1,2]⟩
  !r.fits && r.packedRecords.isEmpty
#guard
  let r := run ⟨#[0x100000000,0,0]⟩
  !r.fits && r.packedRecords.isEmpty
#guard
  let r := run ⟨#[0,0xffffffff,0]⟩
  !r.fits && r.packedRecords.isEmpty

end ParserProofs.Tests.JVMJarRecords

end

section

/-! ## ManifestWrap -/

namespace ParserProofs.Tests

open ParserProofs

def bytes (s : String) : List Nat := s.toList.map Char.toNat

-- no main: version header + empty line only.
example : mwManifest [] false = bytes "Manifest-Version: 1.0\r\n" ++ [13, 10] := by decide

-- short main-class line fits in one line.
example : mwManifest (bytes "Main-Class: A") true =
    bytes "Manifest-Version: 1.0\r\n" ++ bytes "Main-Class: A" ++ [13, 10, 13, 10] := by decide

-- exactly 70 content bytes: single line, no continuation.
example : mwManifest (List.replicate 70 65) true =
    bytes "Manifest-Version: 1.0\r\n" ++ List.replicate 70 65 ++ [13, 10, 13, 10] := by decide +kernel

-- 71 bytes wraps: first line 70, continuation space + 1 byte.
example : mwManifest (List.replicate 71 65) true =
    bytes "Manifest-Version: 1.0\r\n" ++ List.replicate 70 65 ++ [13, 10, 32, 65, 13, 10, 13, 10] := by decide +kernel

-- roundtrip: unwrap of the wrapped body recovers the content.
example : mwUnwrap (mwWrapAux 71 (List.replicate 71 65) 0) false = List.replicate 71 65 := by decide +kernel

-- roundtrip over multiple continuation lines (200 bytes).
example : mwUnwrap (mwWrapAux 200 (List.replicate 200 66) 0) false = List.replicate 200 66 := by decide +kernel

-- roundtrip with varied bytes incl multibyte UTF-8 fragments.
example : mwUnwrap (mwWrapAux 150 (List.range 150) 0) false = List.range 150 := by decide +kernel

-- physical line length limit: every emitted line ≤ 72 bytes incl CRLF.
def linesWithinLimit : List Nat → Nat → Bool
  | [], _ => true
  | 13 :: 10 :: rest, n => n + 2 ≤ 72 && linesWithinLimit rest 0
  | _ :: rest, n => linesWithinLimit rest (n + 1)

example : linesWithinLimit (mwWrapAux 300 (List.replicate 300 67) 0) 0 = true := by decide +kernel

-- empty main line content with hasMain produces just the final CRLF.
example : mwManifest [] true = bytes "Manifest-Version: 1.0\r\n" ++ [13, 10] := by decide

end ParserProofs.Tests

end
