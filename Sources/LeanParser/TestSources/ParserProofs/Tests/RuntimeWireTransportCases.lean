import ParserProofs.Runtime.DescriptionTransport
import ParserProofs.Runtime.CoroutineGCRuntime
import ParserProofs.Runtime.FlowArgumentToCollect
import ParserProofs.Runtime.ImplicitItUsage
import ParserProofs.Runtime.StdlibRuntimeSupportRuntime

section

/-! ## DescriptionTransport -/

set_option warningAsError true

namespace ParserProofs.Tests.DescriptionTransport

open ParserProofs.Runtime.DescriptionTransport

example : readU64 (ByteArray.mk #[0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08]) 0 =
    some (0x0807060504030201, 8) := by decide +kernel

example : readU64 (pushU64LE ByteArray.empty 0) 0 = some (0, 8) := by decide +kernel

example : readU64 (pushU64LE ByteArray.empty 0xFFFFFFFFFFFFFFFF) 0 =
    some (0xFFFFFFFFFFFFFFFF, 8) := by decide +kernel

example : readU64 (pushU64LE (ByteArray.mk #[0xAA, 0xBB]) 0x0102030405060708) 2 =
    some (0x0102030405060708, 10) := by decide +kernel

example : readU64 (ByteArray.mk #[0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07]) 0 = none := by
  decide +kernel

example : readU64 (ByteArray.mk #[0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08]) 1 = none := by
  decide +kernel

example : readBool (pushU64LE ByteArray.empty 0) 0 = some (false, 8) := by decide +kernel
example : readBool (pushU64LE ByteArray.empty 1) 0 = some (true, 8) := by decide +kernel
example : readBool (pushU64LE ByteArray.empty 2) 0 = none := by decide +kernel
example : readBool (ByteArray.mk #[0, 0, 0]) 0 = none := by decide +kernel

example : readFlag (pushU64LE ByteArray.empty 0) 0 = some (false, 8) := by decide +kernel
example : readFlag (pushU64LE ByteArray.empty 1) 0 = some (true, 8) := by decide +kernel
example : readFlag (pushU64LE ByteArray.empty 42) 0 = some (true, 8) := by decide +kernel
example : readFlag (ByteArray.mk #[1, 2]) 0 = none := by decide +kernel

example : readByteBool (ByteArray.mk #[0]) 0 = some (false, 1) := by decide +kernel
example : readByteBool (ByteArray.mk #[1]) 0 = some (true, 1) := by decide +kernel
example : readByteBool (ByteArray.mk #[255]) 0 = some (true, 1) := by decide +kernel
example : readByteBool (ByteArray.mk #[1]) 1 = none := by decide +kernel
example : readByteBool ByteArray.empty 0 = none := by decide +kernel

example : readString (pushStringFrame ByteArray.empty "") 0 = some ("", 8) := by decide +kernel
example : readString (pushStringFrame ByteArray.empty "hello") 0 = some ("hello", 13) := by
  decide +kernel
example : readString (pushStringFrame ByteArray.empty "日本語") 0 = some ("日本語", 17) := by
  decide +kernel

example : readString (pushU64LE ByteArray.empty 5 ++ ByteArray.mk #[0x61, 0x62]) 0 = none := by
  decide +kernel

example : readString (pushU64LE ByteArray.empty 2 ++ ByteArray.mk #[0xFF, 0xFE]) 0 = none := by
  decide +kernel

example : readOptionalString (pushU64LE ByteArray.empty 0 ++ ByteArray.mk #[0xFF]) 0 =
    some (none, 8) := by decide +kernel

example : readOptionalString (pushStringFrame (pushU64LE ByteArray.empty 1) "ok") 0 =
    some (some "ok", 18) := by decide +kernel

example : readOptionalString (pushU64LE ByteArray.empty 2) 0 = none := by decide +kernel

example : readStrings ByteArray.empty 0 0 = some ([], 0) := by decide +kernel

example :
    let buf := pushStringFrame (pushStringFrame (pushU64LE ByteArray.empty 2) "a") "日本語"
    readStringList buf 0 = some (["a", "日本語"], 34) := by decide +kernel

example : readStrings (pushU64LE ByteArray.empty 0) 0 0x10000000 = none := by decide +kernel

example : readStringList (pushU64LE ByteArray.empty 0x10000000) 0 = none := by decide +kernel

example : packByteArray ByteArray.empty = #[0] := by decide +kernel
example : packByteArray (ByteArray.mk #[0x42]) = #[1, 0x42] := by decide +kernel
example : packByteArray (ByteArray.mk #[1, 2, 3, 4, 5, 6, 7]) =
    #[7, 0x07060504030201] := by decide +kernel
example : packByteArray (ByteArray.mk #[1, 2, 3, 4, 5, 6, 7, 8]) =
    #[8, 0x0807060504030201] := by decide +kernel
example : packByteArray (ByteArray.mk #[1, 2, 3, 4, 5, 6, 7, 8, 9]) =
    #[9, 0x0807060504030201, 9] := by decide +kernel
example : packByteArray (ByteArray.mk #[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]) =
    #[16, 0x0807060504030201, 0x100F0E0D0C0B0A09] := by decide +kernel

example : packString "hello" = #[5, 0x6F6C6C6568] := by decide +kernel
example : packString "日本語" = #[9, 0xAAE8AC9CE6A597E6, 0x9E] := by decide +kernel

end ParserProofs.Tests.DescriptionTransport

end

section

/-! ## RuntimeRowDecoders -/

namespace ParserProofs.Tests.RuntimeRowDecoders

open ParserProofs.Runtime

-- A zero-row graph and a multi-row graph with ordered/duplicate successors.
#guard CoroutineReachabilityScan.decodeGraph #[0] == some #[]
#guard CoroutineReachabilityScan.decodeGraph #[3, 3, 2, 1, 2, 0, 0] == some #[[2, 1, 2], [], []]
#guard (CoroutineReachabilityScan.run ⟨#[2, 3, 1, 0]⟩).valid == 0
private def outOfBoundsBlock := CoroutineReachabilityScan.run ⟨#[1, 1, 1]⟩
#guard outOfBoundsBlock.valid == 0 && outOfBoundsBlock.order == #[]
#guard (CoroutineReachabilityScan.run ⟨#[1, 0, 9]⟩).valid == 0

-- Both tables advance the cursor. Reachable nodes keep ascending output order.
private def twoTables : FlowArgumentClosureScan.Result :=
  FlowArgumentClosureScan.run ⟨#[3, 1, 2, 0, 0, 1, 1, 0, 1, 0, 0]⟩
#guard twoTables.valid == 1 && twoTables.nodes == #[0, 1, 2]
#guard (FlowArgumentClosureScan.run ⟨#[0, 0]⟩).valid == 1
#guard (FlowArgumentClosureScan.run ⟨#[1, 0, 0]⟩).valid == 0
private def outOfBoundsWrite := FlowArgumentClosureScan.run ⟨#[1, 0, 0, 1, 1]⟩
#guard outOfBoundsWrite.valid == 0 && outOfBoundsWrite.nodes == #[]
#guard (FlowArgumentClosureScan.run ⟨#[1, 0, 0, 0, 0]⟩).valid == 0

-- A block root with one child (an `it` reference).
private def nestedItRef : ImplicitItUsage.Result :=
  ImplicitItUsage.run ⟨#[2, 33, 0, 1, 1, 2, 1, 0]⟩
#guard nestedItRef.valid == 1 && nestedItRef.usesImplicitIt == 1
#guard (ImplicitItUsage.run ⟨#[1, 2, 0, 0]⟩).valid == 1
#guard (ImplicitItUsage.run ⟨#[1, 2, 0]⟩).valid == 0
#guard (ImplicitItUsage.run ⟨#[1, 2, 0, 1, 0]⟩).valid == 0
#guard (ImplicitItUsage.run ⟨#[2, 33, 0, 1, 2, 2, 1, 0]⟩).valid == 0
#guard (ImplicitItUsage.run ⟨#[1, 2, 0, 0, 42]⟩).valid == 0

end ParserProofs.Tests.RuntimeRowDecoders

end

section

/-! ## RuntimeObjectDiscoveryWordPlan -/

set_option warningAsError true

namespace ParserProofs.Tests.RuntimeObjectDiscoveryWordPlan

open ParserProofs.Runtime.RuntimeObjectDiscoveryFFI

private def path (value : String) : Array UInt64 :=
  #[value.utf8ByteSize.toUInt64] ++ value.toUTF8.data.map (fun byte => UInt64.ofNat byte.toNat)

#guard (run ⟨#[0, 0]⟩).valid && (run ⟨#[0, 0]⟩).paths == #[0]
#guard (run ⟨#[1, 1] ++ path "fixture.o" ++ #[1] ++ path "fixture-abi.o" ++ #[0, 0, 0, 0]⟩).paths ==
  #[2] ++ path "fixture.o" ++ path "fixture-abi.o"
#guard (run ⟨#[0, 1, 1] ++ path "Runtime.o" ++ path "fixture-whole.o" ++ #[0, 0, 0]⟩).paths ==
  #[1] ++ path "fixture-whole.o"
#guard (run ⟨#[1, 1, 1, 255, 0, 0, 0, 0, 0]⟩).paths == #[1, 1, 255]
#guard !(run ⟨#[0]⟩).valid
#guard !(run ⟨#[0, 2]⟩).valid
#guard !(run ⟨#[0, 0, 0]⟩).valid
#guard !(run ⟨#[1, 1, 1, 256, 0, 0, 0, 0, 0]⟩).valid

end ParserProofs.Tests.RuntimeObjectDiscoveryWordPlan

end
