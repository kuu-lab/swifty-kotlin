import ParserProofs.ArchivePackagingPlans
import ParserProofs.Android
import ParserProofs.Runtime.AndroidRuntime
import ParserProofs.Runtime.DescriptionTransport
import ParserProofs.Runtime.ManifestMergeFFI
import ParserProofs.AndroidDIPlugins
import ParserProofs.Runtime.AndroidDIPluginsRuntime

section

/- Original module: AndroidJavaResources. -/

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

end

section

namespace ParserProofs.Tests.AndroidDuplicateRuntimeEncoding

open ParserProofs.Runtime.HiltViewModelMethodIdentity (versionTag)
open ParserProofs.Runtime.GlanceActivityActionTarget (encodeIndex)

#guard versionTag .none == 0
#guard versionTag .legacy == 1
#guard versionTag .keyed == 2
#guard encodeIndex none == 0
#guard encodeIndex (some 0) == 1
#guard encodeIndex (some 1) == 2
#guard encodeIndex (some 18446744073709551614) == 18446744073709551615
#guard encodeIndex (some 18446744073709551615) == 0
#guard encodeIndex (some 18446744073709551616) == 1

end ParserProofs.Tests.AndroidDuplicateRuntimeEncoding

end

section

/- Original module: AndroidResourceOverlay. -/

namespace ParserProofs.Tests.AndroidResourceOverlay

open ParserProofs.AndroidResourceOverlay

private def bytes (text : String) : AOBytes :=
  (text.toUTF8.toList).map UInt8.toNat

private def zpkg : AOBytes := bytes "z.lib"
private def apkg : AOBytes := bytes "a.lib"
private def appkg : AOBytes := bytes "app"

-- Dependency resources reverse the resolver's dependents-first order.
example : (aoPlan [some zpkg, none, some apkg] appkg false).resourceInputOrder = [2, 1, 0] := by
  decide

-- The app marker is after every library overlay and selects `-R` mode.
example :
    (aoPlan [some zpkg, none, some apkg] appkg true).resourceInputOrder = [2, 1, 0, 3] ∧
    (aoPlan [some zpkg, none, some apkg] appkg true).appResourceInput = .overlay := by
  decide

-- Without library overlays the app archive is the single positional base input.
example :
    (aoPlan [] appkg true).resourceInputOrder = [0] ∧
    (aoPlan [] appkg true).appResourceInput = .base ∧
    (aoPlan [] appkg true).generatesR = true := by
  decide

-- No resources means no input and no `--java` output directory.
example :
    (aoPlan [] appkg false).resourceInputOrder = [] ∧
    (aoPlan [] appkg false).appResourceInput = .none ∧
    (aoPlan [] appkg false).generatesR = false := by
  decide

-- Extra packages are deduplicated, the app package is removed, and the
-- remaining package keys are emitted in lexicographic order.
example :
    (aoPlan [some zpkg, none, some apkg, some zpkg, some appkg] appkg true).extraPackageIndices = [2, 0] := by
  native_decide

-- Byte ordering is prefix-aware, matching package-name ordering.
example :
    aoByteLE (bytes "lib") (bytes "lib.feature") = true ∧
    aoByteLE (bytes "lib.feature") (bytes "lib") = false ∧
    aoByteLE (bytes "lib.b") (bytes "lib2") = true := by
  decide +kernel

end ParserProofs.Tests.AndroidResourceOverlay

end

section

namespace ParserProofs.Tests.HiltClasspathWire

open ParserProofs.Runtime.HiltViewModelClasspath

private def word (n : Nat) : List UInt8 :=
  (List.range 8).map (fun i => UInt8.ofNat (n / 256^i))
private def frame (xs : List UInt8) : List UInt8 := word xs.length ++ xs
private def classRow (present status : Nat) (owner : List UInt8) : List UInt8 :=
  word present ++ word status ++ frame owner ++ word 0
private def emptyRow : List UInt8 := classRow 0 0 []
private def validInput : List UInt8 :=
  word 1 ++ word 0 ++ classRow 1 99 "資料é".toUTF8.toList ++ emptyRow ++ emptyRow
private def scan (xs : List UInt8) : ScanResult := run ⟨xs.toByteArray⟩

#guard (scan validInput).wellFormed == 1
#guard (scan validInput).rejection == 1
#guard (scan (word 1 ++ word 2 ++ emptyRow ++ emptyRow ++ emptyRow)).wellFormed == 0
#guard (scan (word 2 ++ word 0 ++ emptyRow ++ emptyRow ++ emptyRow)).wellFormed == 0
#guard (scan (word 1 ++ word 0 ++ classRow 2 0 [] ++ emptyRow ++ emptyRow)).wellFormed == 0
#guard (scan (word 1 ++ word 0 ++ classRow 1 3 [255] ++ emptyRow ++ emptyRow)).wellFormed == 0
#guard (scan (validInput ++ [0])).wellFormed == 0
#guard (List.range validInput.length).all (fun length => (scan (validInput.take length)).wellFormed == 0)
#guard (scan (word 1 ++ word 0 ++ word 0 ++ word 0 ++ frame [] ++ word 18446744073709551615)).wellFormed == 0

open ParserProofs.HiltViewModel (hiltFacadeOwner hiltViewModelName legacyReifiedDescriptor keyedReifiedDescriptor)
private def methodFrame (owner name descriptor : String) : List UInt8 :=
  word 1 ++ frame owner.toUTF8.toList ++ frame name.toUTF8.toList ++ frame descriptor.toUTF8.toList
private def identity (xs : List UInt8) : UInt8 × UInt64 :=
  let result := ParserProofs.Runtime.HiltViewModelMethodIdentity.run ⟨xs.toByteArray⟩
  (result.wellFormed, result.version)
#guard identity (methodFrame hiltFacadeOwner hiltViewModelName legacyReifiedDescriptor) == (1, 1)
#guard identity (methodFrame hiltFacadeOwner hiltViewModelName keyedReifiedDescriptor) == (1, 2)
#guard identity (methodFrame "資料" "" "🙂") == (1, 0)
#guard ParserProofs.Runtime.HiltViewModelMethodIdentity.parseInput (methodFrame "資料" "" "🙂") == some ("資料", "", "🙂")
#guard ([word 2, word 1 ++ word 0xffffffffffffffff, word 1 ++ frame [255] ++ frame [] ++ frame [], methodFrame "" "" "" ++ [0]] :
  List (List UInt8)).all fun xs => identity xs == (0, 0) && (ParserProofs.Runtime.HiltViewModelMethodIdentity.parseInput xs).isNone
#guard (List.range (methodFrame "" "" "").length).all fun n => identity ((methodFrame "" "" "").take n) == (0, 0)
end ParserProofs.Tests.HiltClasspathWire

end

section

/- Original module: AndroidTypedWordPlans. -/

set_option warningAsError true

namespace ParserProofs.Tests.AndroidTypedWordPlans

open ParserProofs.Runtime

private def wordBytes (text : String) : Array UInt64 :=
  text.toUTF8.data.map fun byte => UInt64.ofNat byte.toNat

private def nameWords (name : String) : Array UInt64 :=
  let bytes := wordBytes name
  #[UInt64.ofNat bytes.size] ++ bytes

example : (AndroidSDKPlatformFFI.run ⟨#[0, 0]⟩).tag = 0 := by decide +kernel

example : (AndroidSDKPlatformFFI.run ⟨#[1, 0]⟩).tag = 2 := by decide +kernel

example :
    let result := AndroidSDKPlatformFFI.run
      ⟨#[1, 3] ++ nameWords "34" ++ nameWords "35.0" ++ nameWords "35" ++ wordBytes "35"⟩
    result.valid = true ∧ result.tag = 1 ∧ result.indices = #[1] := by decide +kernel

#guard
    let result := AndroidSDKPlatformFFI.run
      ⟨#[1, 2] ++ nameWords "9" ++ nameWords "10" ++ wordBytes "99"⟩
    result.valid && result.tag == 2 && result.indices == #[1, 0]

example : (AndroidSDKPlatformFFI.run ⟨#[2, 0]⟩).valid = false := by decide +kernel
example : (AndroidSDKPlatformFFI.run ⟨#[0, 0, 1]⟩).valid = false := by decide +kernel
example : (AndroidSDKPlatformFFI.run ⟨#[0, 1, 1, 256]⟩).valid = false := by decide +kernel
example : (AndroidSDKPlatformFFI.run ⟨#[0, 1, 2, 65]⟩).valid = false := by decide +kernel

#guard
    let result := AndroidXMLAttributeOrderFFI.run
      ⟨nameWords "z" ++ nameWords "android:name" ++ nameWords "package" ++ nameWords "xmlns:android" ++
        nameWords "android:names" ++ #[5, 120, 109, 108, 110, 0]⟩
    result.valid && result.indices == #[3, 1, 2, 0, 4, 5]

#guard (AndroidXMLAttributeOrderFFI.run ⟨#[]⟩).indices == #[]
#guard (AndroidXMLAttributeOrderFFI.run ⟨#[2, 65]⟩).valid == false
#guard (AndroidXMLAttributeOrderFFI.run ⟨#[1, 128]⟩).valid == false

end ParserProofs.Tests.AndroidTypedWordPlans

end

section

/- Original module: ManifestMerge. -/

namespace ParserProofs.Tests

open ParserProofs

def leaf (keyId : Nat) (attrs : List (Nat × Nat) := []) : MMNode := ⟨keyId, keyId, attrs, []⟩

-- new key appends at the end, preserving existing order.
example : ((mmMergeChild 100 (leaf 3) ⟨1, 1, [], [leaf 2]⟩ [] []).children.map MMNode.keyId) == [2, 3] := by
  decide

-- removed path leaves the parent unchanged.
example : (mmMergeChild 100 (leaf 3) ⟨1, 1, [], [leaf 2]⟩ [] [[3]]) == ⟨1, 1, [], [leaf 2]⟩ := by
  native_decide

-- matching key: existing attributes win, missing are added.
example : (mmMergeChild 100 (leaf 2 [(10, 100), (11, 101)]) ⟨1, 1, [], [leaf 2 [(10, 200)]]⟩ [] []) ==
    ⟨1, 1, [], [leaf 2 [(10, 200), (11, 101)]]⟩ := by native_decide

-- nested merge recurses into the matching child.
example : (mmMergeChild 100 ⟨2, 2, [], [leaf 5]⟩ ⟨1, 1, [], [leaf 2]⟩ [] []) ==
    ⟨1, 1, [], [⟨2, 2, [], [leaf 5]⟩]⟩ := by native_decide

-- deeper recursion path uses the child's key path.
example : (mmMergeChild 100 ⟨2, 2, [], [leaf 5]⟩ ⟨1, 1, [], [leaf 2]⟩ [] [[2, 5]]) ==
    ⟨1, 1, [], [leaf 2]⟩ := by native_decide

-- a deeper non-removed grandchild still merges.
example : (mmMergeChild 100 ⟨2, 2, [], [leaf 5]⟩ ⟨1, 1, [], [⟨2, 2, [], [leaf 5 [(7, 70)]]⟩]⟩ [] []) ==
    ⟨1, 1, [], [⟨2, 2, [], [leaf 5 [(7, 70)]]⟩]⟩ := by native_decide

-- multiple children merge in order.
example : ((mmMergeChildren 100 [leaf 3, leaf 4] ⟨1, 1, [], []⟩ [] []).children.map MMNode.keyId) == [3, 4] := by
  decide

-- mergeChildren order: later children see earlier merges.
example : (mmMergeChildren 100 [leaf 3 [(9, 90)], leaf 3 [(9, 91), (8, 80)]] ⟨1, 1, [], []⟩ [] []) ==
    ⟨1, 1, [], [leaf 3 [(9, 90), (8, 80)]]⟩ := by native_decide

end ParserProofs.Tests

namespace ParserProofs.Tests.MetroEntrySelectionWire

open ParserProofs.Runtime.MetroEntrySelection

private def word (n : Nat) : List UInt8 :=
  (List.range 8).map (fun i => UInt8.ofNat (n / 256^i))
private def frame (xs : List UInt8) : List UInt8 := word xs.length ++ xs
private def method (id : Nat) (key : List UInt8) (flags parameters : Nat) : List UInt8 :=
  word id ++ frame key ++ word flags ++ word parameters
private def owner (interfaces : List Nat) (methods : List (List UInt8)) : List UInt8 :=
  word interfaces.length ++ interfaces.flatMap word ++ word methods.length ++ methods.flatten
private def wire (owners : List (List UInt8)) : List UInt8 :=
  word owners.length ++ owners.flatten
private def scan (xs : List UInt8) : Array UInt64 := (run ⟨xs.toByteArray⟩).words
private def validInput : List UInt8 :=
  wire [owner [1] [method 9 "z".toUTF8.toList 1 0], owner [0] [method 7 "é".toUTF8.toList 1 0]]

#guard scan (wire []) == #[1, 0]
#guard scan (wire [owner [] [method 9 "a".toUTF8.toList 1 0]]) == #[1, 1, 9]
#guard scan (wire [owner [] [method 9 "a".toUTF8.toList 3 0]]) == #[0, 9]
#guard scan (wire [owner [] [method 9 "a".toUTF8.toList 1 1]]) == #[0, 9]
#guard scan (wire [owner [] [method 9 "a".toUTF8.toList 5 0]]) == #[0, 9]
#guard scan validInput == #[1, 2, 9, 7]
#guard scan (validInput ++ [0]) == #[2]
#guard (List.range validInput.length).all (fun length => scan (validInput.take length) == #[2])
#guard scan (wire [owner [] [method 9 [255] 1 0]]) == #[2]
#guard scan (word 18446744073709551615) == #[2]

end ParserProofs.Tests.MetroEntrySelectionWire

namespace ParserProofs.Tests.ManifestMergeOutput

open ParserProofs Runtime.ManifestMergeFFI

-- A wide Nat ID must wrap at the UInt64 boundary exactly as before.
private def tree : MMNode :=
  ⟨1, 10, [(20, 21), (22, 23)],
    [⟨2, 18446744073709551617, [], [⟨3, 30, [(31, 32)], []⟩]⟩,
      ⟨4, 40, [], []⟩]⟩

example : treeWords tree = 22 := by native_decide

private def encodedTree : Array UInt64 := #[
  1, 10, 2, 20, 21, 22, 23, 2,
  2, 1, 0, 1,
  3, 30, 1, 31, 32, 0,
  4, 40, 0, 0
]

#eval show IO Unit from do
  let buffer ← IO.mkRef (#[] : Array UInt64)
  writeTree (fun word => buffer.modify (·.push word)) tree
  let actual ← buffer.get
  let expected := encodedTree
  unless actual == expected && actual.size == treeWords tree do
    throw (IO.userError s!"Unexpected manifest encoding: {actual}")
  let some (parsed, next) := parseTree actual.size (fun i => actual[i.val]'i.isLt) 0
    | throw (IO.userError "Unable to parse complete manifest tree")
  buffer.set #[]
  writeTree (fun word => buffer.modify (·.push word)) parsed
  unless next.val == actual.size && (← buffer.get) == actual do
    throw (IO.userError "Manifest tree parse did not round-trip")

private def parseWords (words : Array UInt64) (start : Nat) :
    Option (Nat × List (Nat × Nat) × List Nat × Nat) :=
  (parseTree words.size (fun i => words[i.val]'i.isLt) start).map
    (fun (node, next) => (node.nameId, node.attrs, node.children.map (·.keyId), next.val))

-- Preserve ordered attributes, nested trees, nonzero starts, and unused trailing words.
#guard parseWords (#[999] ++ encodedTree ++ #[555]) 1 ==
  some (10, [(20, 21), (22, 23)], [2, 4], 23)
#guard parseWords (#[1, 10, 0, 0, 2, 20, 0, 0] : Array UInt64) 4 ==
  some (20, [], [], 8)
#guard (List.range encodedTree.size).all (fun length =>
  (parseWords (encodedTree.extract 0 length) 0).isNone)
#guard (parseWords #[1, 10, 18446744073709551615, 0] 0).isNone
#guard (parseWords #[1, 10, 0, 18446744073709551615] 0).isNone

end ParserProofs.Tests.ManifestMergeOutput

end

section

namespace ParserProofs.Tests.GlanceActivityActionCall

open ParserProofs.GlanceActivityAction
open ParserProofs.Runtime.GlanceActivityActionCall

#guard (nthSlot [] 0).isNone
#guard encodeSlotAt [] 0 == 255
#guard encodeSlotAt [.activity, .explicitParameters, .zeroParameters, .defaultMask, .zeroMarker] 0 == 0
#guard encodeSlotAt [.activity, .explicitParameters, .zeroParameters, .defaultMask, .zeroMarker] 1 == 1
#guard encodeSlotAt [.activity, .explicitParameters, .zeroParameters, .defaultMask, .zeroMarker] 2 == 2
#guard encodeSlotAt [.activity, .explicitParameters, .zeroParameters, .defaultMask, .zeroMarker] 3 == 3
#guard encodeSlotAt [.activity, .explicitParameters, .zeroParameters, .defaultMask, .zeroMarker] 4 == 4
#guard encodeSlotAt [.activity, .explicitParameters, .zeroParameters, .defaultMask, .zeroMarker] 5 == 255
#guard (nthSlot [.activity] 18446744073709551615).isNone

end ParserProofs.Tests.GlanceActivityActionCall

end

section

/- Original module: MetroQualifierKey. -/

namespace ParserProofs.Tests.MetroQualifierKey

open ParserProofs.MetroQualifierKey

private def bytes (text : String) : List UInt8 := text.toUTF8.toList
private def text (output : List UInt8) : String := String.fromUTF8! output.toByteArray
private def be32 (value : Nat) : List UInt8 :=
  [UInt8.ofNat (value / 16777216 % 256), UInt8.ofNat (value / 65536 % 256), UInt8.ofNat (value / 256 % 256), UInt8.ofNat (value % 256)]
private def lenBytes (text : String) : List UInt8 := be32 (bytes text).length ++ bytes text
private def ann (descriptor : String) (elements : List UInt8) (count : Nat) : List UInt8 :=
  lenBytes descriptor ++ be32 count ++ elements
private def intElement (name : String) (bits : Nat) : List UInt8 :=
  lenBytes name ++ [1] ++ be32 bits

private def overrideInput : List UInt8 :=
  ann "LQ" (
    intElement "z" 1 ++
    intElement "a" 2 ++
    intElement "z" 3
  ) 3

example : canonicalQualifierKey overrideInput = some (bytes "LQa=I2,z=I3") := by decide +kernel

-- Canonical key order is UTF-8 byte order, including prefixes and high bytes.
private def orderInput : List UInt8 :=
  ann "LQ" (intElement "é" 1 ++ intElement "aa" 2 ++ intElement "a" 3 ++ intElement "z" 4) 4

example : canonicalQualifierKey orderInput = some (bytes "LQa=I3,aa=I2,z=I4,é=I1") := by decide +kernel
example : canonicalQualifierKey (orderInput ++ [0]) = none := by decide +kernel


theorem array_order_is_preserved :
    text (encodeValue (.array [.int 1, .int 2])) = "[I1,I2]" ∧
    text (encodeValue (.array [.int 2, .int 1])) = "[I2,I1]" := by
  decide +kernel

theorem utf8_byte_length_is_used :
    text (encodeValue (.string (bytes "é"))) = "s2:é" ∧
    text (encodeValue (.string (bytes "😀"))) = "s4:😀" := by
  decide +kernel

theorem float_bits_are_preserved :
    text (encodeValue (.float 0x3f800000)) = "F1065353216" ∧
    text (encodeValue (.double 0x3ff0000000000000)) = "D4607182418800017408" := by
  decide +kernel

theorem signed_integer_bits_are_preserved :
    text (encodeValue (.int 0xffffffff)) = "I-1" ∧
    text (encodeValue (.long 0x8000000000000000)) = "J-9223372036854775808" := by
  decide +kernel

theorem integral_tag_matches_legacy_numeric_spelling :
    text (encodeValue (.integral 0xffffffff 66)) = "66:-1" := by
  decide +kernel

theorem nested_annotation_is_canonicalized :
    text (encodeValue (.annotation (bytes "LN") [.mk (bytes "z") (.int 1), .mk (bytes "a") (.int 2)])) =
      "LNa=I2,z=I1" := by
  decide +kernel


theorem nested_explicit_values_override_defaults :
    text (encodeValue (.annotation (bytes "LN")
      [.mk (bytes "first") (.string (bytes "d")),
       .mk (bytes "first") (.string (bytes "x"))])) = "LNfirst=s1:x" := by
  decide +kernel


-- The runtime transport retains its byte count, little-endian lanes and padding.
#guard ParserProofs.Runtime.MetroQualifierKey.packOutput [] == #[0]
#guard ParserProofs.Runtime.MetroQualifierKey.packOutput [255] == #[1, 255]
#guard ParserProofs.Runtime.MetroQualifierKey.packOutput [1, 2, 3, 4, 5, 6, 7] == #[7, 0x07060504030201]
#guard ParserProofs.Runtime.MetroQualifierKey.packOutput [1, 2, 3, 4, 5, 6, 7, 8] == #[8, 0x0807060504030201]
#guard ParserProofs.Runtime.MetroQualifierKey.packOutput [1, 2, 3, 4, 5, 6, 7, 8, 255] == #[9, 0x0807060504030201, 255]
#guard (ParserProofs.Runtime.MetroQualifierKey.run ⟨ByteArray.empty⟩).words == #[0]
#guard (ParserProofs.Runtime.MetroQualifierKey.run ⟨(orderInput ++ [0]).toByteArray⟩).words == #[0]
#guard (ParserProofs.Runtime.MetroQualifierKey.run ⟨orderInput.toByteArray⟩).words ==
  ParserProofs.Runtime.MetroQualifierKey.packOutput (bytes "LQa=I3,aa=I2,z=I4,é=I1")

end ParserProofs.Tests.MetroQualifierKey

end

section

/-! ## Android XML serialization byte packing -/

namespace ParserProofs.Tests.AndroidXMLSerializationWire

open ParserProofs.Runtime.AndroidXMLSerialization
open ParserProofs.Runtime.DescriptionTransport (pushU64LE pushStringFrame)

private def start (name : String) (attributes : List (String × String)) (text : String) : ByteArray :=
  let head := pushStringFrame (pushU64LE (pushU64LE ByteArray.empty 1) 0) name
  let fields := attributes.foldl (fun out (key, value) => pushStringFrame (pushStringFrame out key) value)
    (pushU64LE head attributes.length)
  pushU64LE (pushStringFrame fields text) 0

private def one (event : ByteArray) : ByteArray := pushU64LE ByteArray.empty 1 ++ event
private def empty := run ⟨pushU64LE ByteArray.empty 0⟩
private def simple := run ⟨one (start "x" [] "")⟩
private def escaped := run ⟨one (start "a" [("k", "&")] "日本語")⟩

#guard empty.words == #[39, 0x6576206C6D783F3C, 0x31223D6E6F697372, 0x6F636E652022302E, 0x7475223D676E6964, 0xA3E3F22382D66]
#guard simple.words == #[45, 0x6576206C6D783F3C, 0x31223D6E6F697372, 0x6F636E652022302E, 0x7475223D676E6964, 0x3C0A3E3F22382D66, 0xA3E2F2078]
#guard escaped.words == #[66, 0x6576206C6D783F3C, 0x31223D6E6F697372, 0x6F636E652022302E, 0x7475223D676E6964, 0x3C0A3E3F22382D66, 0x6D6126223D6B2061, 0xE6A597E63E223B70, 0x612F3C9EAAE8AC9C, 0xA3E]
#guard (run ⟨one (start "x" [] "") ++ ByteArray.mk #[0]⟩).words == #[0]
#guard (run ⟨ByteArray.empty⟩).words == #[0]
#guard (run ⟨one (pushU64LE ByteArray.empty 1)⟩).words == #[0]

private def rawEnd := pushU64LE (pushU64LE (pushU64LE ByteArray.empty 0) 2) 1 ++ ByteArray.mk #[255]
private def rawAttribute := pushU64LE ByteArray.empty 1 ++ ByteArray.mk #[255] ++
  pushU64LE ByteArray.empty 1 ++ ByteArray.mk #[0]
#guard readAttributes 1 (rawAttribute.toList ++ [42]) [([1], [2]), ([3], [4])] ==
  some ([([3], [4]), ([1], [2]), ([255], [0])], [42])
#guard readAttributes 0 [42] [([1], [2]), ([3], [4])] == some ([([3], [4]), ([1], [2])], [42])
#guard readEvents 1 (rawEnd.toList ++ [42]) [.end 1 [8], .end 0 [9]] ==
  some ([.end 0 [9], .end 1 [8], .end 2 [255]], [42])
#guard readEvents 0 [42] [.end 1 [8], .end 0 [9]] == some ([.end 0 [9], .end 1 [8]], [42])
#guard (run ⟨one rawEnd⟩).words ==
  ParserProofs.Runtime.DescriptionTransport.packByteArray
    (ParserProofs.AndroidXMLSerialization.serializeEvents [.end 2 [255]]).toByteArray
#guard (run ⟨pushU64LE ByteArray.empty 18446744073709551615⟩).words == #[0]
#guard (run ⟨one (pushU64LE (pushU64LE (pushU64LE ByteArray.empty 0) 0) 18446744073709551615)⟩).words == #[0]
#guard (run ⟨one (pushU64LE (pushU64LE (pushU64LE ByteArray.empty 2) 0) 0)⟩).words == #[0]
#guard (run ⟨one (pushU64LE (pushStringFrame (pushU64LE (pushU64LE ByteArray.empty 1) 0) "x") 18446744073709551615)⟩).words == #[0]

end ParserProofs.Tests.AndroidXMLSerializationWire

end

section
namespace ParserProofs.Tests.AndroidStandardListControls
open ParserProofs.AndroidSDKVersion
#guard avStripReversedZeros [] == []
#guard avStripReversedZeros [0,0,7,0,-1] == [7,0,-1]
#guard avStripReversedZeros [0,0,0] == []
#guard avNormalizeComponents [0,4,0,0] == [0,4]
#guard avBytesLess [] [0]
#guard !(avBytesLess [255] [0])
#guard avBytesLess [255] [255,0]
#guard !(avBytesLess [255,0] [255,0])
#guard avBytesLess [0,255] [1,0]
open ParserProofs.AndroidXMLSerialization
#guard trimChars [' ', '\t', 'x', ' ', '\n'] == ['x']
end ParserProofs.Tests.AndroidStandardListControls
end
