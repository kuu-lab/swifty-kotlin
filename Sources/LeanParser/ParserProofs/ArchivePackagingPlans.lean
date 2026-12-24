import Init.Data.List.Lemmas
import Init.Data.List.Sublist
import Std.Data.HashSet.Lemmas

section

/- Original module: AndroidArchiveResources. -/

section

namespace ParserProofs.AndroidAAREntry

inductive Kind where
  | ignored
  | classpathJar
  | resource
  | asset
  | nativeLibrary
  | manifest
  deriving DecidableEq

private def isClasspathJar (name : List UInt8) : Bool :=
  name == "classes.jar".toUTF8.toList ||
    ("libs/".toUTF8.toList.isPrefixOf name && ".jar".toUTF8.toList.isSuffixOf name)

private def isResource (name : List UInt8) : Bool :=
  "res/".toUTF8.toList.isPrefixOf name

private def isAsset (name : List UInt8) : Bool :=
  "assets/".toUTF8.toList.isPrefixOf name

private def isNativeLibrary (name : List UInt8) : Bool :=
  "jni/".toUTF8.toList.isPrefixOf name && ".so".toUTF8.toList.isSuffixOf name

private def isManifest (name : List UInt8) : Bool :=
  name == "AndroidManifest.xml".toUTF8.toList

def classify (name : List UInt8) : Kind :=
  if isClasspathJar name then .classpathJar
  else if isResource name then .resource
  else if isAsset name then .asset
  else if isNativeLibrary name then .nativeLibrary
  else if isManifest name then .manifest
  else .ignored

theorem ignored_iff (name : List UInt8) :
    classify name = .ignored ↔
      (isClasspathJar name || isResource name || isAsset name ||
        isNativeLibrary name || isManifest name) = false := by
  unfold classify
  repeat (first | split | simp_all)

end ParserProofs.AndroidAAREntry

end

section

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

end ParserProofs.AndroidJavaResources

end

end

section

/- Original module: AndroidManifestPlans. -/

section

/-!
# Android manifest merge (KUU-4947)

Models `mergeChild` in `CompilerCore/Driver/AndroidManifestMerger.swift`
over normalized trees: element keys are host-computed and interned (the
key rule — singleton, `android:name`, serialized nameless elements — is a
pure function of the element), removal paths are interned strings, and
attribute names/values are interned. The merge semantics are entirely in
the model:

- a child whose path is in the removal set leaves the parent unchanged
- a key matching an existing child recurses: existing attributes win,
  missing attributes are added, children merge in order
- a new key appends the child, preserving existing child order

Trees are encoded pre-order: each node carries its key id, attribute list
(as interned key/value id pairs), and ordered children.
-/

namespace ParserProofs

structure MMNode where
  keyId : Nat
  /-- Opaque payload: interned tag name, carried through the merge. -/
  nameId : Nat
  attrs : List (Nat × Nat)
  children : List MMNode
  deriving Repr

/-- Attribute merge: existing values win, missing keys are appended in the
    child's original attribute order. -/
def mmMergeAttrs (existing : List (Nat × Nat)) (additions : List (Nat × Nat)) : List (Nat × Nat) :=
  existing ++ additions.filter (fun (k, _) => existing.all (fun (k2, _) => k2 != k))

private def mmMergeAttrsFast (existing : List (Nat × Nat)) (additions : List (Nat × Nat)) :
    List (Nat × Nat) :=
  let keys := Std.HashSet.ofList (existing.map Prod.fst)
  existing ++ additions.filter (fun entry => !keys.contains entry.1)

@[csimp] private theorem mmMergeAttrs_eq_fast : @mmMergeAttrs = @mmMergeAttrsFast := by
  funext existing additions
  simp only [mmMergeAttrs, mmMergeAttrsFast]
  congr 1
  apply List.filter_congr
  intro entry _
  apply Bool.eq_iff_iff.mpr
  simp only [Bool.not_eq_true', List.all_eq_true, bne_iff_ne, Prod.forall,
    Std.HashSet.contains_ofList, List.contains_eq_mem, decide_eq_false_iff_not,
    List.mem_map, Prod.exists]
  constructor
  · rintro hall ⟨k2, v2, hin, heq⟩
    exact hall k2 v2 hin heq
  · intro hfalse k2 v2 hin heq
    exact hfalse ⟨k2, v2, hin, heq⟩

/-- Path membership test. Paths are encoded as lists of key ids. -/
def mmPathIn (path : List Nat) (removals : List (List Nat)) : Bool :=
  removals.contains path

/-- Boolean equality over trees, bounded by fuel (structural mutual
    recursion is not accepted directly; fuel always suffices in practice). -/
def mmBeqF : Nat → MMNode → MMNode → Bool
  | 0, _, _ => false
  | fuel + 1, a, b =>
    a.keyId == b.keyId && a.nameId == b.nameId && a.attrs == b.attrs && mmListBeqF fuel a.children b.children
where
  mmListBeqF : Nat → List MMNode → List MMNode → Bool
    | _, [], [] => true
    | 0, _, _ => false
    | fuel + 1, x :: xs, y :: ys => mmBeqF (fuel + 1) x y && mmListBeqF fuel xs ys
    | _, _, _ => false

def mmBeq (a b : MMNode) : Bool := mmBeqF 100000 a b

instance : BEq MMNode where beq := mmBeq

/-- First index whose key matches, if any. -/
def mmFirstMatch : List MMNode → Nat → Nat → Option Nat
  | [], _, _ => none
  | c :: rest, k, idx =>
    if c.keyId == k then some idx else mmFirstMatch rest k (idx + 1)

mutual
/-- Merge one child into the parent node. `fuel` bounds recursion; the entry
    point passes the combined tree size, which always suffices because each
    recursive step strictly descends into subnodes. -/
def mmMergeChildF (fuel : Nat) (child : MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  match fuel with
  | 0 => parent
  | fuel' + 1 =>
    let childPath := path ++ [child.keyId]
    if mmPathIn childPath removals then parent
    else
      match mmFirstMatch parent.children child.keyId 0 with
      | none => { parent with children := parent.children ++ [child] }
      | some idx =>
        match parent.children[idx]? with
        | none => parent
        | some existing =>
          let mergedAttrs := mmMergeAttrs existing.attrs child.attrs
          let withAttrs : MMNode := { existing with attrs := mergedAttrs }
          let merged := mmMergeChildrenF fuel' child.children withAttrs childPath removals
          { parent with children := parent.children.set idx merged }

/-- Merge a list of children into the parent, in order. -/
def mmMergeChildrenF (fuel : Nat) (children : List MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  match fuel with
  | 0 => parent
  | fuel' + 1 =>
    match children with
    | [] => parent
    | c :: rest => mmMergeChildrenF fuel' rest (mmMergeChildF fuel' c parent path removals) path removals
end

/-- Merge one child into the parent node. `fuel` must bound the total node
    visits; the host passes the combined node count (each recursion level
    consumes strictly more than one unit). -/
def mmMergeChild (fuel : Nat) (child : MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  mmMergeChildF fuel child parent path removals

/-- Merge a list of children into the parent, in order. -/
def mmMergeChildren (fuel : Nat) (children : List MMNode) (parent : MMNode) (path : List Nat) (removals : List (List Nat)) : MMNode :=
  mmMergeChildrenF fuel children parent path removals

end ParserProofs

end

section

namespace ParserProofs.ManifestResolution

def substituteApplicationID (applicationID : String) (pieces : List String) : String :=
  String.intercalate applicationID pieces

def isClassAttribute (element attributeName : String) : Bool :=
  ["activity", "activity-alias", "service", "receiver", "provider", "application",
    "instrumentation"].contains element &&
  ["android:name", "android:targetActivity", "android:backupAgent"].contains attributeName

def qualify (packageName element attributeName value : String) (leadingDot anyDot : Bool) : String :=
  if !isClassAttribute element attributeName then value
  else if leadingDot then packageName ++ value
  else if anyDot || value.isEmpty then value
  else packageName ++ "." ++ value

theorem substitution_without_match (applicationID value : String) :
    substituteApplicationID applicationID [value] = value := rfl

theorem qualify_nonclass (packageName element attributeName value : String) (leadingDot anyDot : Bool)
    (h : isClassAttribute element attributeName = false) :
    qualify packageName element attributeName value leadingDot anyDot = value := by
  simp [qualify, h]

theorem qualify_empty (packageName element attributeName : String) (anyDot : Bool) :
    qualify packageName element attributeName "" false anyDot = "" := by
  have empty : "".isEmpty = true := rfl
  simp [qualify, empty]

theorem qualify_leading_dot (packageName element attributeName value : String) (anyDot : Bool)
    (h : isClassAttribute element attributeName = true) :
    qualify packageName element attributeName value true anyDot = packageName ++ value := by
  simp [qualify, h]

theorem qualify_internal_dot (packageName element attributeName value : String) :
    qualify packageName element attributeName value false true = value := by
  simp [qualify]

end ParserProofs.ManifestResolution

end

end

section

/-!
# JAR manifest Main-Class wrapping (KUU-4951)

Models the manifest assembly in `JVMJarArchive.emit`: the constant
`Manifest-Version: 1.0` header, then the `Main-Class: <dotted name>` line
wrapped so no physical line exceeds 72 bytes including CRLF — first line
carries up to 70 content bytes, continuation lines a leading space plus up
to 69 content bytes — then a final empty line.

Bytes are modelled as `Nat`. Input: the `Main-Class: ...` content bytes and
whether a main class exists. Output: the full manifest byte sequence.
-/

namespace ParserProofs

/-- `Manifest-Version: 1.0\r\n` as bytes. -/
def mwVersionHeader : List Nat :=
  ("Manifest-Version: 1.0".toList.map Char.toNat) ++ [13, 10]

/-- Emit the wrapped Main-Class lines (no trailing empty line). Fuel is the
    input length; every iteration consumes at least one byte. -/
def mwWrapAux : Nat → List Nat → Nat → List Nat
  | _, [], _ => []
  | 0, _, _ => []
  | fuel + 1, bytes, offset =>
    if bytes.length ≤ offset then []
    else
      let isFirst := offset == 0
      let take := if isFirst then 70 else 69
      let chunk := (bytes.drop offset).take take
      let lineBytes := (if isFirst then [] else [32]) ++ chunk ++ [13, 10]
      lineBytes ++ mwWrapAux fuel bytes (offset + chunk.length)

/-- Full manifest bytes for the given Main-Class content and main flag. -/
def mwManifest (mainLine : List Nat) (hasMain : Bool) : List Nat :=
  let body := if hasMain then mwWrapAux mainLine.length mainLine 0 else []
  mwVersionHeader ++ body ++ [13, 10]

private def mwWrapFastGo : Nat → Bool → List Nat → Array Nat → Array Nat
  | 0, _, _, out => out
  | _ + 1, _, [], out => out
  | fuel + 1, isFirst, b :: bs, out =>
    let rem := b :: bs
    let take := if isFirst then 70 else 69
    let chunk := rem.take take
    let out := if isFirst then out else out.push 32
    let out := chunk.foldl Array.push out
    let out := (out.push 13).push 10
    mwWrapFastGo fuel false (rem.drop take) out

private def mwManifestFast (mainLine : List Nat) (hasMain : Bool) : List Nat :=
  let body := if hasMain then (mwWrapFastGo mainLine.length true mainLine #[]).toList else []
  mwVersionHeader ++ body ++ [13, 10]

private theorem foldl_push_toList {α : Type} (xs : List α) (out : Array α) :
    (xs.foldl Array.push out).toList = out.toList ++ xs := by
  simp

private theorem mwWrapFastGo_eq (fuel : Nat) (bytes : List Nat) (offset : Nat)
    (out : Array Nat) :
    (mwWrapFastGo fuel (offset == 0) (bytes.drop offset) out).toList =
      out.toList ++ mwWrapAux fuel bytes offset := by
  induction fuel generalizing offset out with
  | zero =>
    cases bytes <;> simp [mwWrapFastGo, mwWrapAux]
  | succ fuel ih =>
    by_cases hlt : offset < bytes.length
    · cases hdrop : bytes.drop offset with
      | nil =>
        have hlen := congrArg List.length hdrop
        simp at hlen
        omega
      | cons b bs =>
        have hnonempty : bytes ≠ [] := by
          intro hnil
          subst hnil
          simp at hlt
        have hstep : mwWrapAux (fuel + 1) bytes offset =
            ((if (offset == 0) then [] else [32]) ++ (bytes.drop offset).take (if (offset == 0) then 70 else 69) ++ [13, 10]) ++
              mwWrapAux fuel bytes (offset + ((bytes.drop offset).take (if (offset == 0) then 70 else 69)).length) := by
          cases bytes with
          | nil => exact absurd rfl hnonempty
          | cons x xs =>
            simp only [mwWrapAux, Nat.not_le.mpr hlt, ↓reduceIte]
        rw [hstep]
        simp only [mwWrapFastGo]
        have hnext_drop : bytes.drop (offset + ((b :: bs).take (if (offset == 0) then 70 else 69)).length) =
            (b :: bs).drop (if (offset == 0) then 70 else 69) := by
          rw [← List.drop_drop, hdrop]
          by_cases hle : (if (offset == 0) then 70 else 69) ≤ (b :: bs).length
          · rw [List.length_take_of_le hle]
          · have hge : (b :: bs).length ≤ (if (offset == 0) then 70 else 69) := by omega
            rw [List.take_of_length_le hge, List.drop_eq_nil_of_le (Nat.le_refl _), List.drop_eq_nil_of_le hge]
        have hih := ih (offset + ((b :: bs).take (if (offset == 0) then 70 else 69)).length)
          ((((if (offset == 0) then out else out.push 32)
            |> (b :: bs |>.take (if (offset == 0) then 70 else 69)).foldl Array.push).push 13).push 10)
        have hflag : (offset + ((b :: bs).take (if (offset == 0) then 70 else 69)).length == 0) = false := by
          by_cases ho : offset = 0 <;> simp [ho]
        rw [hflag, hnext_drop] at hih
        rw [hdrop]
        simpa [foldl_push_toList, List.append_assoc,
          show (if offset = 0 then out else out.push 32).toList =
            out.toList ++ (if offset = 0 then [] else [32]) by
            by_cases ho : offset = 0 <;> simp [ho]] using hih
    · have hle : bytes.length ≤ offset := Nat.le_of_not_lt hlt
      have hdrop : bytes.drop offset = [] := List.drop_eq_nil_of_le hle
      rw [hdrop]
      cases bytes with
      | nil => simp [mwWrapFastGo, mwWrapAux]
      | cons b bs =>
        simp only [List.length_cons] at hle
        simp [mwWrapFastGo, mwWrapAux, hle]

@[csimp] private theorem mwManifest_eq_fast : @mwManifest = @mwManifestFast := by
  funext mainLine hasMain
  simp only [mwManifest, mwManifestFast]
  cases hasMain with
  | false => rfl
  | true =>
    have h := mwWrapFastGo_eq mainLine.length mainLine 0 #[]
    simp only [beq_self_eq_true, List.drop_zero, List.nil_append] at h
    rw [h]

/-- Strip continuation spaces and line breaks: inverse used by the tests.
    Collects content bytes of the Main-Class section (everything between the
    version header and the final empty line, dropping CR/LF and the space at
    each continuation start). -/
def mwUnwrap : List Nat → Bool → List Nat
  | [], _ => []
  | 13 :: 10 :: rest, _ =>
    -- end of a physical line: the next byte (if any) starts a continuation
    mwUnwrap rest true
  | 32 :: rest, true =>
    -- continuation leading space: dropped
    mwUnwrap rest false
  | b :: rest, _ => b :: mwUnwrap rest false

end ParserProofs

end
