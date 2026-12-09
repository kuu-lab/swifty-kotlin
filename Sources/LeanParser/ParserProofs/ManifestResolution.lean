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
