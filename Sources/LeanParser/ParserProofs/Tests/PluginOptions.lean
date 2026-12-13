import ParserProofs.CompilerPluginsCore

namespace ParserProofs.Tests.PluginOptions

open ParserProofs.CLIArguments ParserProofs.PluginOptions

example : valuesFor repeatedFixture (asciiBytes "example") (asciiBytes "annotation") =
    some [asciiBytes "first", asciiBytes "second=with=equals:and:colon", asciiBytes ""] := by
  decide +kernel

example : valuesFor (ParserProofs.CLIArguments.encodeInput [asciiBytes "plugin::=empty=key"])
    (asciiBytes "") (asciiBytes "") = some [asciiBytes "empty=key"] := by
  decide

example : plan [1, 2, 3] = [] := by decide

end ParserProofs.Tests.PluginOptions
