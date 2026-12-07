import ParserProofs.CLIArguments

namespace ParserProofs.WatchIncremental

open ParserProofs.CLIArguments (asciiBytes)

private def isDirectFlag (arg : List UInt8) : Bool :=
  arg == asciiBytes "--incremental" ||
  arg == asciiBytes "--incremental-cache" ||
  arg == asciiBytes "--no-incremental"

private def isFrontendFlag (arg : List UInt8) : Bool :=
  arg == asciiBytes "incremental" || arg == asciiBytes "no-incremental"

def explicitlyConfigured : List (List UInt8) → Bool
  | [] => false
  | arg :: rest =>
    isDirectFlag arg ||
    (arg == asciiBytes "-Xfrontend" && rest.head?.any isFrontendFlag) ||
    explicitlyConfigured rest

def shouldAppend (isJVM : Bool) (args : List (List UInt8)) : Bool :=
  !isJVM && !explicitlyConfigured args

theorem jvm_never_appends (args : List (List UInt8)) : shouldAppend true args = false := rfl

theorem explicit_configuration_prevents_append (isJVM : Bool) (args : List (List UInt8))
    (configured : explicitlyConfigured args = true) : shouldAppend isJVM args = false := by
  simp [shouldAppend, configured]

end ParserProofs.WatchIncremental
