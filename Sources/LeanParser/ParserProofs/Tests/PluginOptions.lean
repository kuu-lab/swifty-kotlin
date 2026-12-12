import ParserProofs.CompilerPluginsCore

namespace ParserProofs.Tests.PluginOptions

open ParserProofs.CLIArguments ParserProofs.PluginOptions

example : valuesFor repeatedFixture (asciiBytes "example") (asciiBytes "annotation") =
    some [asciiBytes "first", asciiBytes "second=with=equals:and:colon", asciiBytes ""] := by
  native_decide

example : valuesFor (ParserProofs.CLIArguments.encodeInput [asciiBytes "plugin::=empty=key"])
    (asciiBytes "") (asciiBytes "") = some [asciiBytes "empty=key"] := by
  native_decide

example : plan [1, 2, 3] = [] := by native_decide

end ParserProofs.Tests.PluginOptions
