import Init.Data.List.Find
import Init.Omega

/-! Package boundaries and JDK import selection used by JVM classpath extraction. -/

namespace ParserProofs.JVMJDKPackageBoundary

def packagePrefixLength (uppercase : List Bool) : Nat :=
  match uppercase.dropLast with
  | _ :: _ :: candidates => 2 + candidates.findIdx id
  | _ => 0

theorem fewerThanThreeComponents (uppercase : List Bool) (h : uppercase.length < 3) :
    packagePrefixLength uppercase = 0 := by
  match uppercase with
  | [] | [_] | [_, _] => rfl
  | _ :: _ :: _ :: _ =>
    simp only [List.length_cons] at h
    omega

theorem scanningTheTerminalCannotChangeTheBoundary (first second terminal : Bool)
    (middle : List Bool) :
    packagePrefixLength ((first :: second :: middle) ++ [terminal]) =
      2 + min ((middle ++ [terminal]).findIdx id) middle.length := by
  have terminalDrop : [terminal].dropLast = [] := rfl
  simp only [packagePrefixLength, List.dropLast_append_of_ne_nil (by simp : [terminal] ≠ []),
    terminalDrop, List.append_nil, List.findIdx_append]
  have middleBound := List.findIdx_le_length (p := id) (xs := middle)
  split <;> omega

end ParserProofs.JVMJDKPackageBoundary

namespace ParserProofs.JVMJDKImportSelection

structure Selection where
  usesKotlinPath : Bool
  recursiveImport : Bool
  includeConcurrentParent : Bool
  deriving DecidableEq

def usesKotlinPath (path : String) : Bool :=
  path == "kotlin.io.path" || path.startsWith "kotlin.io.path." || path == "kotlin.io.Path"

def select (path packagePath : String) : Selection :=
  if usesKotlinPath path then
    ⟨true, false, false⟩
  else
    let concurrent := packagePath == "java/util/concurrent"
    ⟨false, concurrent || packagePath == "java/time" || packagePath == "java/nio", concurrent⟩

theorem kotlin_path_skips_imported_package (path packagePath : String)
    (isPath : usesKotlinPath path = true) :
    select path packagePath = ⟨true, false, false⟩ := by
  simp [select, isPath]

theorem concurrent_parent_requires_recursive_import (path packagePath : String)
    (includesParent : (select path packagePath).includeConcurrentParent = true) :
    (select path packagePath).recursiveImport = true := by
  by_cases isPath : usesKotlinPath path = true
  · simp [select, isPath] at includesParent
  · simp [select, isPath] at includesParent ⊢
    simp [includesParent]

end ParserProofs.JVMJDKImportSelection

section

/- Original module: JVMJavaNominalTypePlanning. -/

/-! Ancestry and Kotlin type mapping for imported JVM Java classes. -/

section
namespace ParserProofs.JVMJavaAncestry

-- Each name is its own inclusive ancestor. The caller queries direct parents,
-- not the imported class, whose visible parent list may have been rewritten.
def propagate (children : Array (List Nat)) (initial : Array UInt64)
    (root : Nat) (bit : UInt64) : Array UInt64 := Id.run do
  let mut masks := initial
  let mut pending := [root]
  -- Mark on enqueue: each vertex is enqueued at most once for this bit.
  masks := masks.set! root (masks[root]! ||| bit)
  for _ in [:children.size] do
    let parent :: rest := pending | break
    pending := rest
    for child in children[parent]! do
      let value := masks[child]!
      if value &&& bit == 0 then
        masks := masks.set! child (value ||| bit)
        pending := child :: pending
  return masks

def classify (children : Array (List Nat)) : Array UInt64 := Id.run do
  let mut masks := Array.replicate children.size (0 : UInt64)
  for root in [:min 4 children.size] do
    masks := propagate children masks root (1 <<< root.toUInt64)
  return masks

end ParserProofs.JVMJavaAncestry
end

section
namespace ParserProofs.JVMJavaToKotlinClassMap

def mappedTypes : List (String × String) := [
  ("java/lang/CharSequence", "kotlin.CharSequence"),
  ("java/lang/Comparable", "kotlin.Comparable<*>"),
  ("java/lang/Cloneable", "kotlin.Cloneable"),
  ("java/lang/Throwable", "kotlin.Throwable"),
  ("java/lang/Exception", "kotlin.Exception"),
  ("java/lang/RuntimeException", "kotlin.RuntimeException"),
  ("java/lang/Error", "kotlin.Error"),
  ("java/lang/AssertionError", "kotlin.AssertionError"),
  ("java/lang/Integer", "kotlin.Int"),
  ("java/lang/Long", "kotlin.Long"),
  ("java/lang/Double", "kotlin.Double"),
  ("java/lang/Float", "kotlin.Float"),
  ("java/lang/Boolean", "kotlin.Boolean"),
  ("java/lang/Byte", "kotlin.Byte"),
  ("java/lang/Short", "kotlin.Short"),
  ("java/lang/Character", "kotlin.Char"),
  ("java/lang/Number", "kotlin.Number"),
  ("java/lang/StringBuilder", "kotlin.text.StringBuilder"),
  ("java/lang/Appendable", "kotlin.text.Appendable"),
  ("java/lang/Deprecated", "kotlin.Deprecated"),
  ("java/lang/Enum", "kotlin.Enum<*>"),
  ("java/lang/Iterable", "kotlin.collections.Iterable<*>"),
  ("java/util/Iterator", "kotlin.collections.Iterator<*>"),
  ("java/util/Collection", "kotlin.collections.Collection<*>"),
  ("java/util/List", "kotlin.collections.List<*>"),
  ("java/util/Set", "kotlin.collections.Set<*>"),
  ("java/util/Map", "kotlin.collections.Map<*, *>"),
  ("java/util/ListIterator", "kotlin.collections.ListIterator<*>"),
  ("java/util/Map$Entry", "kotlin.collections.Map.Entry<*, *>"),
  -- SequencedCollection.reversed() covariantly returns List while its own signature
  -- erases to SequencedCollection; Collection keeps the stub override return-compatible.
  ("java/util/SequencedCollection", "kotlin.collections.Collection<*>"),
  ("java/util/SequencedSet", "kotlin.collections.Set<*>")
]

def javaLangExceptions : List String := [
  "NoSuchElementException", "UnsupportedOperationException", "Throwable", "Error",
  "AssertionError", "Exception", "RuntimeException", "IllegalArgumentException",
  "IllegalStateException", "IndexOutOfBoundsException", "ArrayIndexOutOfBoundsException",
  "ArithmeticException", "NumberFormatException", "NullPointerException",
  "ClassCastException", "NegativeArraySizeException", "OutOfMemoryError"
]

-- Erased Class references render as Class<*> so generic Class<T> extensions apply (KUU-4524).
def referenceOverrides : List (String × String) := [
  ("java/lang/String", "kotlin.String"),
  ("java/lang/Object", "kotlin.Any"),
  ("kotlin/coroutines/Continuation", "kotlin.coroutines.Continuation<*>"),
  ("java/lang/Class", "java.lang.Class<*>")
]

inductive SupertypeRule where
  | blocked
  | fixed (kotlin : String)
  | whenCovered (kotlin : String)
  | erased
  deriving DecidableEq, Repr

def supertypeOverrides : List (String × SupertypeRule) := [
  ("java/lang/Object", .fixed "kotlin.Any"),
  ("java/lang/String", .fixed "kotlin.String"),
  ("java/lang/Enum", .blocked),
  ("java/lang/Record", .blocked)
]

def signatureOverrides : List (String × String) := [
  ("java/lang/Object", "kotlin.Any"),
  ("java/lang/String", "kotlin.String"),
  ("java/lang/Comparable", "kotlin.Comparable")
]

def annotationTypes : List (String × String) := [
  ("java/lang/Class", "kotlin.reflect.KClass<*>")
]

structure PrimitiveDescriptor where
  descriptor : String
  kotlin : String
  array : Option String
  deriving DecidableEq, Repr

def primitiveDescriptors : List PrimitiveDescriptor := [
  ⟨"B", "kotlin.Byte", some "kotlin.ByteArray"⟩,
  ⟨"C", "kotlin.Char", some "kotlin.CharArray"⟩,
  ⟨"D", "kotlin.Double", some "kotlin.DoubleArray"⟩,
  ⟨"F", "kotlin.Float", some "kotlin.FloatArray"⟩,
  ⟨"I", "kotlin.Int", some "kotlin.IntArray"⟩,
  ⟨"J", "kotlin.Long", some "kotlin.LongArray"⟩,
  ⟨"S", "kotlin.Short", some "kotlin.ShortArray"⟩,
  ⟨"Z", "kotlin.Boolean", some "kotlin.BooleanArray"⟩,
  ⟨"V", "kotlin.Unit", none⟩
]

def lookup (table : List (String × α)) (name : String) : Option α :=
  (table.find? (·.1 == name)).map (·.2)

def typeBase (kotlin : String) : String :=
  String.ofList (kotlin.toList.takeWhile (· ≠ '<'))

def javaLangPrefix : String := "java/lang/"

def mappedType (name : String) : Option String := lookup mappedTypes name

def isJavaLangException (name : String) : Bool :=
  name.startsWith javaLangPrefix && javaLangExceptions.contains (name.drop javaLangPrefix.length).toString

def mappedException (name : String) : Option String :=
  if isJavaLangException name then mappedType name else none

def referenceType (name : String) : Option String :=
  (lookup referenceOverrides name).or (mappedType name)

-- Supertypes keep the erased JDK name because Java method stubs cannot satisfy the
-- property-style members of Kotlin mapped types; covered classes get no stub, so they
-- fall back to the provided Kotlin counterpart.
def supertypeRule (name : String) : SupertypeRule :=
  match lookup supertypeOverrides name, mappedException name, mappedType name with
  | some rule, _, _ => rule
  | none, some kotlin, _ => .fixed kotlin
  | none, none, some kotlin => .whenCovered (typeBase kotlin)
  | none, none, none => .erased

def supertypeName (covered : Bool) (name : String) : Option (Option String) :=
  match supertypeRule name with
  | .blocked => some none
  | .fixed kotlin => some (some kotlin)
  | .whenCovered kotlin => if covered then some (some kotlin) else none
  | .erased => none

def signatureBase (name : String) : Option String :=
  (lookup signatureOverrides name).or ((mappedType name).map typeBase)

def annotationType (name : String) : Option String := lookup annotationTypes name

def resolvesToKotlinDecl (covered : Bool) (name : String) : Bool :=
  covered && (mappedType name).isSome

def primitiveArrayOf (kotlin : String) : Option String :=
  (primitiveDescriptors.find? (·.kotlin == kotlin)).bind (·.array)

def classNames : List String :=
  (mappedTypes.map (·.1) ++ javaLangExceptions.map (javaLangPrefix ++ ·) ++ referenceOverrides.map (·.1) ++
    supertypeOverrides.map (·.1) ++ signatureOverrides.map (·.1) ++ annotationTypes.map (·.1)).eraseDups

theorem mappedTypesUnique : (mappedTypes.map (·.1)).Nodup := by decide +kernel

theorem descriptorsUnique : (primitiveDescriptors.map (·.descriptor)).Nodup := by decide +kernel

theorem mappedTypesTargetKotlin :
    mappedTypes.all (fun row => row.2.startsWith "kotlin.") = true := by decide +kernel

theorem primitiveArraysAppendArray :
    primitiveDescriptors.all (fun row => row.array.all (· == row.kotlin ++ "Array")) = true := by decide +kernel

theorem mappedExceptionsAreThrowables :
    classNames.all (fun name => (mappedException name).all fun kotlin =>
      ["kotlin.Throwable", "kotlin.Exception", "kotlin.RuntimeException", "kotlin.Error",
       "kotlin.AssertionError"].contains kotlin) = true := by decide +kernel

theorem signatureComparableDropsStarProjection :
    signatureBase "java/lang/Comparable" = some "kotlin.Comparable" ∧
      mappedType "java/lang/Comparable" = some "kotlin.Comparable<*>" := by decide +kernel

theorem signatureBaseIsMappedBase :
    classNames.all (fun name => (lookup signatureOverrides name).isSome ||
      signatureBase name == (mappedType name).map typeBase) = true := by decide +kernel

theorem coveredSupertypeIsMappedBase :
    classNames.all (fun name => (lookup supertypeOverrides name).isSome || (mappedException name).isSome ||
      supertypeName true name == (mappedType name).map (some ∘ typeBase)) = true := by decide +kernel

theorem uncoveredSupertypeKeepsErasedName :
    classNames.all (fun name => (lookup supertypeOverrides name).isSome || (mappedException name).isSome ||
      supertypeName false name == none) = true := by decide +kernel

theorem resolvesToKotlinDeclNeedsCoverage :
    classNames.all (fun name => !resolvesToKotlinDecl false name) = true := by decide +kernel

end ParserProofs.JVMJavaToKotlinClassMap
end

end
