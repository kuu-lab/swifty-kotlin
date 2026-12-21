import ParserProofs.TypeSignatureEncoding

namespace ParserProofs.Tests.TypeSignatureEncoding

open ParserProofs.TypeSignatureEncoding

example :
    functionType ["I", "Q<J>"] (some "L例.Box;") ["KC<T-12>", "X<A&N>"] "U" true true =
      "KSF2<C2<I,Q<J>>,RL例.Box;,KC<T-12>,X<A&N>,U>" := by decide

example :
    classType (namedClass ["例", "Box"]) ["I", covariant "Q<J>", contravariant "U", "*"] =
      "L例.Box<I,O<Q<J>>,N<U>,*>;" := by decide

end ParserProofs.Tests.TypeSignatureEncoding
