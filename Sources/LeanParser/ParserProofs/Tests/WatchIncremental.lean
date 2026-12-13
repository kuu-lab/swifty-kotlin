import ParserProofs.Runtime.IncrementalCacheRuntime

namespace ParserProofs.Tests.WatchIncremental

open ParserProofs.CLIArguments
open ParserProofs.WatchIncremental

private def args (strings : List String) : List (List UInt8) :=
  strings.map asciiBytes

example : shouldAppend false (args ["-Xfrontend", "", "incremental"]) = true := by
  decide

example : shouldAppend false (args ["-Xfrontend", "-Xfrontend", "incremental"]) = false := by
  decide

example : shouldAppend false (args ["--incremental-cache"]) = false := by
  decide

example : parseInput (ParserProofs.CLIArguments.encodeInput
    (args ["", "日本語", "-Xfrontend", "no-incremental"])) =
    some (args ["", "日本語", "-Xfrontend", "no-incremental"]) := by
  decide

example : parseInput (ParserProofs.CLIArguments.encodeInput (args ["input.kt"]) ++ [0]) = none := by
  decide

example : parseInput ((ParserProofs.CLIArguments.encodeInput (args ["input.kt"])).take 20) = none := by
  decide

end ParserProofs.Tests.WatchIncremental
