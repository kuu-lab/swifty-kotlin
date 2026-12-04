import ParserProofs.InlineRecursiveCallees

namespace ParserProofs.Tests.InlineRecursiveCallees

open ParserProofs.InlineRecursiveCallees

-- Self recursion, mutual recursion, a caller of the cycle, and an independent
-- acyclic component: only the first three positions are recursive-reaching.
#guard ircRecursiveCallees #[[1], [0], [1], [4], []] == [0, 1, 2]
#guard ircRecursiveCallees #[[1], [2], []] == []
#guard ircRecursiveCallees #[[0]] == [0]
#guard ircRecursiveCallees #[] == []

end ParserProofs.Tests.InlineRecursiveCallees
