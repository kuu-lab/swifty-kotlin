import ParserProofs.Runtime.CoroutineGCRuntime
import ParserProofs.Runtime.DescriptionTransport
import ParserProofs.Runtime.FlowArgumentToCollect
import ParserProofs.Runtime.ImplicitItAndLambdaSnapshotRuntime
import ParserProofs.Runtime.StdlibRuntimeSupportRuntime
import ParserProofs.Runtime.SamWithReceiverPluginRuntime
import ParserProofs.StdlibRuntimeSupport

section

section

/-! ## SAM plugin byte decoding -/

namespace ParserProofs.Tests.SamPluginTransport

open ParserProofs.Runtime.DescriptionTransport (pushStringFrame pushU64LE)
open ParserProofs.Runtime.PluginSelection

example : readWord (pushU64LE (ByteArray.mk #[0xAA]) 0xFEDCBA9876543210) 1 =
    some (0xFEDCBA9876543210, 9) := by decide
example : readWord (ByteArray.mk #[0,1,2,3,4,5,6]) 0 = none := by decide
example : readWord ByteArray.empty 0xFFFFFFFF = none := by decide
example : readString (pushStringFrame (ByteArray.mk #[0xAA]) "日本語") 1 =
    some ("日本語", 18) := by decide
example : readString (pushU64LE ByteArray.empty 1 ++ ByteArray.mk #[0xFF]) 0 = none := by decide
example : readString (pushU64LE ByteArray.empty 0xFFFFFFFFFFFFFFFF) 0 = none := by decide

end ParserProofs.Tests.SamPluginTransport

end

section
namespace ParserProofs.Tests.StdlibArtifactCompatibilityCursor
open ParserProofs.Runtime.StdlibArtifactCompatibilityFFI

private def frame (s : Option String) : Array UInt64 :=
  match s with
  | none => #[0,0]
  | some s =>
    let units := s.toList.map (fun c => UInt64.ofNat c.toNat)
    #[1, UInt64.ofNat units.length] ++ units.toArray

private def fields (profile : Option String) (expected : String) : List (Option String) :=
  [some "KSwiftKStdlib", some "stdlib", some "2.4.20", some "2.4.20",
   some "compiler", some "compiler", some "aarch64", some "aarch64",
   profile, some expected, some "hash", some "hash"]

private def wire (version : UInt64) (xs : List (Option String)) : Array UInt64 :=
  xs.foldl (fun acc x => acc ++ frame x) #[1,version]

private def result (words : Array UInt64) : Bool × UInt64 × UInt64 × UInt64 :=
  let r := run ⟨words⟩
  (r.valid,r.code,r.version,r.profile)

private def good := wire 2 (fields none "full")
#guard result good == (true,1,2,0)
#guard result (wire 1 (fields none "full")) == (true,2,0,0)
#guard result (wire 2 (fields (some "minimal") "minimal")) == (true,1,2,1)
#guard result (wire 3 (fields none "full")) == (true,2,0,0)
#guard result (wire 2 ((fields none "full").set 1 (some "wrong"))) == (true,4,0,0)
#guard result (wire 2 ((fields none "full").set 3 none)) == (false,0,0,0)
#guard result (wire 2 ((fields none "full").set 11 (some "wrong"))) == (true,9,0,0)
#guard result (good.push 0) == (false,0,0,0)
#guard result (good.extract 0 (good.size - 1)) == (false,0,0,0)
#guard result (good.set! 2 2) == (false,0,0,0)
#guard result (good.set! 4 65536) == (false,0,0,0)
#guard result (good.set! 3 18446744073709551615) == (false,0,0,0)
#guard result (#[] : Array UInt64) == (false,0,0,0)

end ParserProofs.Tests.StdlibArtifactCompatibilityCursor
end

/- Original test module: StdlibRuntimeSupportCases. -/

section

open ParserProofs.Runtime.RuntimeArrayComponentFFI

#guard (run ⟨0x1ffffffff, 7⟩).element == some 0xffffffff
#guard (run ⟨0x280000000, 7⟩).element == some 0x80000000
#guard (run ⟨0x3ffffffff, 0xffffffff⟩).element == some 0xffffffff
#guard (run ⟨0x4ffffffff, 7⟩).element == some 7
#guard (run ⟨0xffffffffffffffff, 7⟩).element.isNone
#guard (run ⟨0, 7⟩).element.isNone

end

section

/-! ## RuntimeVariant -/

namespace ParserProofs.Tests.RuntimeVariant

open ParserProofs.RuntimeVariant

private def variant (category usage platform environment elements : Nat) : RVVariant :=
  { category, usage, platform, environment, elements }

-- Android (4+2) beats plain JVM (2) and omitted platform (1).
example : rvSelect #[variant 1 1 2 0 1, variant 1 1 1 1 2, variant 1 1 0 0 1] = some 1 := by decide

-- Omitted category/elements use their defaults; omitted platform is eligible.
example : rvSelect #[variant 0 1 0 0 0] = some 0 := by decide

-- Ties keep input order.
example : rvSelect #[variant 1 1 1 1 1, variant 1 1 1 1 2] = some 0 := by decide

-- Wrong usage/category/platform/elements are not candidates.
example : rvSelect #[variant 1 2 1 1 1, variant 2 1 1 1 1, variant 1 1 3 1 1, variant 1 1 1 1 3] = none := by
  decide

-- A standard JVM environment lowers the score but remains eligible.
example : rvSelect #[variant 1 1 2 2 1, variant 1 1 0 0 1] = some 0 := by decide

end ParserProofs.Tests.RuntimeVariant

end

section

/-! ## ValueClassReadPlan -/

set_option warningAsError true

namespace ParserProofs.ValueClassReadPlan.Tests

def sampleInput : Input :=
  { executingConstructorThis := false
    valueClassReceiver := true
    nullableUnderlyingReceiver := false
    nullableUnderlyingRepresentation := false
    primitivePayloadUnbox := true
    nullableReferenceBackedReceiver := true
    nonNullValueClassReceiver := true
    receiverAlreadyRawPayload := false }

#guard usesZeroClassID { sampleInput with receiverAlreadyRawPayload := true } == true

end ParserProofs.ValueClassReadPlan.Tests

end

section

/-! ## StdlibTemplate -/

namespace ParserProofs.Tests

open ParserProofs

def mk (cls tc : Nat) (types : Array Nat := #[]) (flags : Nat := 0) : STLine :=
  ⟨cls, tc, types, flags⟩

def c0 : STLine := mk 0 0 #[] 2  -- content line, prologue-tolerated flag irrelevant outside prologue
def cb : STLine := mk 0 0        -- plain content line

-- minimal valid template: file, header, body, content.
example : (match stScan [mk 1 1 #[0], mk 2 0, mk 3 0, cb] with | .inl _ => true | _ => false) = true := by decide

-- success roles: content in body section is role 2.
example : (match stScan [mk 1 1 #[0], mk 2 0, mk 3 0, cb] with
  | .inl plan => plan.roles == [0, 0, 0, 2]
  | _ => false) = true := by decide

-- header content is role 1.
example : (match stScan [mk 1 1 #[0], mk 2 0, cb, mk 3 0] with
  | .inl plan => plan.roles == [0, 0, 1, 0]
  | _ => false) = true := by decide

-- missing body section: EOF error.
example : (stScan [mk 1 1 #[0], mk 2 0]) = .inr .eofMissingSections := by decide

-- unterminated conditional: EOF error.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0]]) = .inr .eofUnterminated := by decide +kernel

-- nested conditional fails at line 3 with reason 6.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], mk 4 1 #[0]]) = .inr (.at 4 6) := by decide +kernel

-- double else fails.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], mk 6 0, mk 6 0]) = .inr (.at 5 8) := by decide +kernel

-- unexpected end fails.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 7 0]) = .inr (.at 3 9) := by decide

-- unknown type in only fails with reason 7.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[1]]) = .inr (.at 3 7) := by decide +kernel

-- else flips the condition: body line after else keeps inverted snapshot.
example : (match stScan [mk 1 1 #[0], mk 3 0, mk 4 1 #[0], cb, mk 6 0, cb, mk 7 0] with
  | .inl plan =>
    plan.conds == [(0, 0), (0, 0), (0, 0), (1, 1), (0, 0), (1, 0), (0, 0)]
  | _ => false) = true := by decide +kernel

-- non-directive content in prologue: tolerated when empty/comment (flag 2).
example : (match stScan [mk 0 0 #[] 2, mk 1 1 #[0], mk 3 0] with | .inl _ => true | _ => false) = true := by decide

-- non-tolerated content in prologue fails with reason 2.
example : (stScan [cb, mk 1 1 #[0], mk 3 0]) = .inr (.at 1 2) := by decide

-- header before any file fails with reason 5.
example : (stScan [mk 2 0]) = .inr (.at 1 5) := by decide

-- empty directive fails with reason 3.
example : (stScan [mk 1 1 #[0], mk 9 0]) = .inr (.at 2 3) := by decide

-- bad placeholder in body content fails with reason 1.
example : (stScan [mk 1 1 #[0], mk 3 0, mk 0 0 #[] 1]) = .inr (.at 3 1) := by decide

-- file without types fails with reason 4.
example : (stScan [mk 1 0, mk 3 0]) = .inr (.at 1 4) := by decide

-- known types across multiple file directives accumulate.
example : (match stScan [mk 1 1 #[0], mk 1 1 #[1], mk 3 0, mk 4 1 #[1], mk 7 0] with | .inl _ => true | _ => false) = true := by decide +kernel

end ParserProofs.Tests

end

end

section

/- Original test module: RuntimeWireTransportCases. -/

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

example : readMany (readU64 ByteArray.empty) 0 13 = some ([], 13) := by decide +kernel

example :
    let bytes := pushU64LE (pushU64LE (ByteArray.mk #[0xAA]) 7) 42
    readMany (readU64 bytes) 2 1 = some ([7, 42], 17) := by decide +kernel

example :
    let bytes := pushU64LE ByteArray.empty 7 ++ ByteArray.mk #[0xAA]
    readMany (readU64 bytes) 2 0 = none := by decide +kernel

example : readMany (readU64 ByteArray.empty) 0x10000000 0 = none := by decide +kernel

example :
    ParserProofs.Runtime.BundledPredeclare.readTextList [0xFF] 0 = some ([], [0xFF]) := by decide

example :
    ParserProofs.Runtime.BundledPredeclare.readTextList
      [1,0,0,0,65,2,0,0,0,66,67,0xFF] 2 = some ([[65], [66,67]], [0xFF]) := by decide

example :
    ParserProofs.Runtime.BundledPredeclare.readTextList [1,0,0,0,65,2,0,0,0,66] 2 = none := by decide

example : readStrings ByteArray.empty 0 0 = some ([], 0) := by decide +kernel

example :
    let buf := pushStringFrame (pushStringFrame (pushU64LE ByteArray.empty 2) "a") "日本語"
    readStringList buf 0 = some (["a", "日本語"], 34) := by decide +kernel

example : readStrings (pushU64LE ByteArray.empty 0) 0 0x10000000 = none := by decide +kernel

example : readStringList (pushU64LE ByteArray.empty 0x10000000) 0 = none := by decide +kernel

example : appendPacked #[] ByteArray.empty = #[] := by decide +kernel
example : appendPacked #[7, 42] ByteArray.empty = #[7, 42] := by decide +kernel
example : appendPacked #[7, 42] (ByteArray.mk #[0xFF]) = #[7, 42, 0xFF] := by decide +kernel
example : appendPacked #[] (ByteArray.mk #[1,2,3,4,5,6,7,8]) =
    #[0x0807060504030201] := by decide +kernel
example : appendPacked #[0xFFFFFFFFFFFFFFFF] (ByteArray.mk #[1,2,3,4,5,6,7,8,9]) =
    #[0xFFFFFFFFFFFFFFFF, 0x0807060504030201, 9] := by decide +kernel
example : appendPacked (appendPacked #[7] (ByteArray.mk #[1,2])) (ByteArray.mk #[3]) =
    #[7, 0x0201, 3] := by decide +kernel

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

#guard !(run ⟨#[18446744073709551615]⟩).valid
#guard !(run ⟨#[1, 18446744073709551615]⟩).valid
#guard !(run ⟨#[1, 1, 18446744073709551615]⟩).valid
#guard !(run ⟨#[0, 1, 18446744073709551615]⟩).valid
#guard !(run ⟨#[1, 0, 0, 0, 0, 18446744073709551615]⟩).valid
#guard !(run ⟨#[1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 18446744073709551615]⟩).valid
end ParserProofs.Tests.RuntimeObjectDiscoveryWordPlan

end

end

section

/-! ## Bundled predeclare counted wire records -/

namespace ParserProofs.Tests.BundledPredeclareCountedWire

open ParserProofs.Runtime.BundledPredeclare

private def u32 (n : Nat) : List UInt8 :=
  (List.range 4).map fun i => UInt8.ofNat (n / 256^i)

private def frame (xs : List UInt8) : List UInt8 := u32 xs.length ++ xs
private def texts (xs : List (List UInt8)) : List UInt8 := u32 xs.length ++ xs.flatMap frame

private def selector (n : UInt8) : List UInt8 := texts [[107]] ++ [1] ++ texts [[n]]
private def nominal (n : UInt8) : List UInt8 := [1] ++ frame [n]
private def row (n : UInt8) : List UInt8 :=
  texts [[107]] ++ [1] ++ texts [[n]] ++ u32 1 ++ selector n ++ texts [[n, 65]] ++ [0] ++
    texts [] ++ texts [] ++ texts [] ++ [0]
private def file (n : UInt8) : List UInt8 :=
  texts [[107]] ++ [1, 1, 1] ++ u32 1 ++ nominal n

example : (readRows (row 65 ++ row 66 ++ [255]) 2).map
    (fun (xs, rest) => (xs.map (·.ownerNominals), rest)) = some ([[[65, 65]], [[66, 65]]], [255]) := by decide
example : parseInput (u32 1 ++ u32 0 ++ u32 0) = none := by decide
example : parseInput (u32 2 ++ u32 0 ++ u32 0) = none := by decide
example : parseInput (u32 3 ++ u32 0 ++ u32 0) = some ([], []) := by decide
example : readNominalSelector (texts [[107]] ++ [4] ++ texts [[65]]) = none := by decide
example : (readRows (row 65 ++ row 66 ++ [255]) 2).map
    (fun (xs, rest) => (xs.map (·.authoredNominals), rest)) =
    some ([[⟨[[107]], 1, [[65]]⟩], [⟨[[107]], 1, [[66]]⟩]], [255]) := by decide
example : (readRows (row 65 ++ row 66 ++ [255]) 2).map
    (fun (xs, rest) => (xs.map (·.names), rest)) = some ([[[65]], [[66]]], [255]) := by decide
example : readRows (row 65 ++ [0]) 2 = none := by decide
example : (readNominalDecls (nominal 65 ++ nominal 66 ++ [255]) 2).map
    (fun (xs, rest) => (xs.map (·.name), rest)) = some ([[65], [66]], [255]) := by decide
example : readNominalDecls (nominal 65 ++ [0]) 2 = none := by decide
example : (readSourceFiles (file 65 ++ file 66 ++ [255]) 2).map
    (fun (xs, rest) => (xs.map (fun f => f.decls.map (·.name)), rest)) = some ([[[65]], [[66]]], [255]) := by decide
example : readSourceFiles (file 65 ++ [0]) 2 = none := by decide

end ParserProofs.Tests.BundledPredeclareCountedWire

end

section
namespace ParserProofs.Tests.BundledStdlibPackageSelectionWire
open ParserProofs.Runtime.BundledStdlibPackageSelection
#guard (run ⟨#[1, 0, 0, 0]⟩).valid == 1 && (run ⟨#[1, 0, 0, 0]⟩).kind == 0
#guard (run ⟨#[1, 1, 10, 1, 1, 1, 10, 0]⟩).kind == 1
#guard
  let direct := run ⟨#[1, 0, 1, 1, 1, 10, 1, 1, 10, 0]⟩
  let parent := run ⟨#[1, 0, 1, 1, 1, 10, 1, 2, 10, 20, 1]⟩
  direct.kind == 2 && direct.importIndexPlusOne == 1 &&
    parent.kind == 3 && parent.importIndexPlusOne == 1
#guard
  ([#[], #[2, 0, 0, 0], #[1, 18446744073709551615], #[1, 0, 18446744073709551615],
    #[1, 0, 0, 18446744073709551615], #[1, 0, 1, 2], #[1, 0, 0, 1, 0, 2],
    #[1, 0, 1, 1, 1], #[1, 0, 0, 0, 0]] : List (Array UInt64)).all fun words =>
    let result := run ⟨words⟩
    result.valid == 0 && result.kind == 0 && result.importIndexPlusOne == 0
end ParserProofs.Tests.BundledStdlibPackageSelectionWire
end
