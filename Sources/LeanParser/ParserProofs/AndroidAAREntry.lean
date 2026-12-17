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
