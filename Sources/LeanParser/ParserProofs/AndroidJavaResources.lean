import Init.Data.List.Lemmas
import Init.Data.List.Sublist

namespace ParserProofs.AndroidJavaResources

private def bytes (text : String) : List UInt8 := text.toUTF8.toList
private def slash : UInt8 := 0x2F
private def dot : UInt8 := 0x2E

private def splitStep (byte : UInt8) (parts : List (List UInt8)) : List (List UInt8) :=
  if byte == slash then [] :: parts
  else match parts with
    | [] => [[byte]]
    | part :: rest => (byte :: part) :: rest

def components (path : List UInt8) : List (List UInt8) :=
  (path.foldr splitStep [[]]).filter (!·.isEmpty)

private theorem split_at_slash (leading suffix : List UInt8) (noSlash : slash ∉ leading) :
    (leading ++ slash :: suffix).foldr splitStep [[]] = leading :: suffix.foldr splitStep [[]] := by
  induction leading with
  | nil => simp [splitStep]
  | cons byte rest ih =>
    have h : byte ≠ slash ∧ slash ∉ rest := by
      simpa [List.mem_cons, eq_comm] using noSlash
    simp [splitStep, ih h.2, h.1]

theorem components_at_slash (leading suffix : List UInt8) (noSlash : slash ∉ leading) :
    components (leading ++ slash :: suffix) =
      (if leading.isEmpty then [] else [leading]) ++ components suffix := by
  rw [components, split_at_slash leading suffix noSlash, components, List.filter_cons]
  cases leading <;> rfl

private def allowedComponent (part : List UInt8) : Bool :=
  part.head? != some dot && part.head? != some 0x5F && part.getLast? != some 0x7E

private def allowedPath (path : List UInt8) (parts : List (List UInt8)) : Bool :=
  !path.contains 0 && path.head? != some slash && !(bytes ".class").isSuffixOf path &&
    parts.all allowedComponent

private def rootExclusions : List (List UInt8) :=
  ["LICENSE", "LICENSE.TXT", "NOTICE", "NOTICE.TXT"].map bytes

private def metadataFileExclusions : List (List UInt8) :=
  rootExclusions ++ [bytes "MANIFEST.MF", bytes "INDEX.LIST"]

private def metadataSuffixExclusions : List (List UInt8) :=
  [".SF", ".RSA", ".DSA", ".EC", ".KOTLIN_MODULE"].map bytes

private def metadataDirectoryExclusions : List (List UInt8) :=
  ["maven", "proguard", "com.android.tools", "versions"].map bytes

private def allowedMetadataFile (file : List UInt8) : Bool :=
  !metadataFileExclusions.contains file && !metadataSuffixExclusions.any (·.isSuffixOf file)

private def allowedLocation (upper : List UInt8) : List (List UInt8) → Bool
  | [] => false
  | [_] => !rootExclusions.contains upper
  | first :: second :: rest =>
    first != bytes "META-INF" ||
      match rest with
      | [] => allowedMetadataFile (upper.drop (bytes "META-INF/").length)
      | _ :: _ => !metadataDirectoryExclusions.contains second

def isPackaged (path upper : List UInt8) : Bool :=
  let parts := components path
  allowedPath path parts && allowedLocation upper parts

theorem isPackaged_iff (path upper : List UInt8) :
    isPackaged path upper = true ↔
      0 ∉ path ∧ path.head? ≠ some slash ∧ ¬ bytes ".class" <:+ path ∧
      (∀ part ∈ components path,
        part.head? ≠ some dot ∧ part.head? ≠ some 0x5F ∧ part.getLast? ≠ some 0x7E) ∧
      allowedLocation upper (components path) = true := by
  simp [isPackaged, allowedPath, allowedComponent, List.all_eq_true, Bool.eq_false_iff, and_assoc]

theorem rejects_nul (path upper : List UInt8) (hasNul : 0 ∈ path) :
    isPackaged path upper = false := by
  simp [isPackaged, allowedPath, hasNul]

theorem rejects_parent_component (path upper : List UInt8) (parent : [dot, dot] ∈ components path) :
    isPackaged path upper = false := by
  apply Bool.eq_false_iff.mpr
  intro accepted
  exact ((isPackaged_iff path upper).mp accepted).2.2.2.1 _ parent |>.1 rfl

theorem ordinary_location (upper first second : List UInt8) (rest : List (List UInt8))
    (ordinary : first ≠ bytes "META-INF") :
    allowedLocation upper (first :: second :: rest) = true := by
  simp [allowedLocation, ordinary]

theorem root_location_iff (upper part : List UInt8) :
    allowedLocation upper [part] = true ↔ upper ∉ rootExclusions := by
  simp [allowedLocation]

theorem direct_metadata_location_iff (upper second : List UInt8) :
    allowedLocation upper [bytes "META-INF", second] = true ↔
      let file := upper.drop (bytes "META-INF/").length
      file ∉ metadataFileExclusions ∧ ∀ ext ∈ metadataSuffixExclusions, ¬ ext <:+ file := by
  simp [allowedLocation, allowedMetadataFile]

theorem nested_metadata_location_iff (upper second third : List UInt8) (rest : List (List UInt8)) :
    allowedLocation upper (bytes "META-INF" :: second :: third :: rest) = true ↔
      second ∉ metadataDirectoryExclusions := by
  simp [allowedLocation]

example : components (bytes "資料//é/🙂/") = [bytes "資料", bytes "é", bytes "🙂"] := by
  decide +kernel

example : isPackaged (bytes "資料/文..字/🙂.json") (bytes "資料/文..字/🙂.JSON") = true := by
  decide +kernel

example : isPackaged (bytes "資料/../🙂.json") (bytes "資料/../🙂.JSON") = false := by
  decide +kernel

end ParserProofs.AndroidJavaResources
