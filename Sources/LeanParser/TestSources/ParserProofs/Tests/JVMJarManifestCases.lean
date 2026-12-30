import ParserProofs.Runtime.JVMConstantToRaw
import ParserProofs.Runtime.JVMClassfileRuntime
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
namespace ParserProofs.Tests.JVMConstantPoolSharedTransport
open ParserProofs.Runtime.JVMConstantPoolSeeding

private def frame (entry : List UInt8) : List UInt8 := u64LE entry.length ++ entry
private def input (entries : List (List UInt8)) (trailer : List UInt8 := []) : ByteArray :=
  (u64LE entries.length ++ entries.flatMap frame ++ trailer).toByteArray

#guard readU64LE [255,255,255,255,255,255,255,255,7] == some (18446744073709551615, [7])
#guard readU64LE [0,0,0,0,0,0,0] == none
#guard parseEntries 0 [255,1,2] == some ([], [255,1,2])
#guard parseEntries 1 (frame [1,2] ++ [9,8]) == some ([[1,2]],[9,8])
#guard parseEntries 1 (u64LE 18446744073709551615 ++ [1]) == none
#guard parseEntries 2 (frame [1,2]) == none
#guard packOutput [] == #[0]
#guard packOutput [0,1,2,3,4,5,6,7,255] == #[9,0x0706050403020100,255]
#guard packChunk [0,1,2,3,4,5,6,7,255] == 0x0706050403020100
#guard (run ⟨input []⟩).words == #[16,1,0]
#guard (run ⟨input [[1,2]] [9,8]⟩).words == #[34,1,1,2,1,513]
#guard (run ⟨(u64LE 18446744073709551615 ++ [0]).toByteArray⟩).words == #[8,0]
#guard (run ⟨input [[17,0,0,0,1],[18,0,0,0,2]]⟩).words ==
    packOutput (encodePlan (some ([[3,0,0,0,0],[3,0,0,0,0]],[true,false])))

-- Preserve the original count framing and zip truncation even for direct
-- wrapper calls with mismatched flag counts; the actual seed plan is aligned.
#guard encodeEntry ([1,2], true) == u64LE 2 ++ u64LE 1 ++ [1,2]
#guard encodeEntries [[1,2],[3]] [true] == u64LE 2 ++ u64LE 2 ++ u64LE 1 ++ [1,2]
#guard encodeEntries [[1,2]] [false,true] == u64LE 1 ++ u64LE 2 ++ u64LE 0 ++ [1,2]
#guard encodeEntries [[1,2]] [] == u64LE 1
#guard encodePlan none == u64LE 0

-- The ordinary narrow maximum also exercises the bounded output traversal.
#guard
  let words := (run ⟨input (List.replicate 65534 [3,0,0,0,1])⟩).words
  words.size == 172030 && words[0]? == some 1376230 &&
    words[1]? == some 1 && words[2]? == some 65534 &&
    words[3]? == some 5 && words[4]? == some 1
#guard (run ⟨input (List.replicate 65535 [3,0,0,0,1])⟩).words == #[8,0]

-- A maximal valid wide-entry pool uses alternating long entries and their
-- reserved slots. The old native recursive decoder exhausts the normal stack.
#guard
  let entries := (List.replicate 32767 [[5,0,0,0,0,0,0,0,1], []]).flatten
  let words := (run ⟨input entries⟩).words
  words.size == 167934 && words[0]? == some 1343463 &&
    words[1]? == some 1 && words[2]? == some 65534

end ParserProofs.Tests.JVMConstantPoolSharedTransport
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
