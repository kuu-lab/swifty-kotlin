import base64
from pathlib import Path
import unittest

import census


class Sources(unittest.TestCase):
    def test_manifest_scope(self):
        declarations = [
            {"path": "kotlin/Common.kt", "commonSource": True},
            {"path": "declarations/AlsoKotlin.kt"},
            {"path": "kotlin/Candidate.kt"},
        ]
        data = {"schemaVersion": 2, "declarations": declarations}
        self.assertEqual(list(census.candidates(data)), ["jvm/kotlin/Candidate.kt"])
        for wrong in ("kotlin/../Bad.kt", "kotlin/Missing.kt.tmpl", "kotlin/Candidate.kt"):
            with self.assertRaises(ValueError):
                census.candidates({**data, "declarations": declarations + [{"path": wrong}]})

    def test_native_template_uses_bundled_variant(self):
        template = """//@ file A @bundled @jvm Int
//@ header
package kotlin
//@ body
//@ only @jvm
jvm
//@ end
//@ only @bundled
bundled
//@ end
//@ except @bundled @jvm
{{T}}
//@ end
"""
        self.assertEqual(list(census.expand(template, Path("A.kt.tmpl"))),
                         [(Path("A.kt"), "package kotlin\nbundled\n\nInt\n")])

    def test_multi_output_template(self):
        template = """//@ file A Int Double
//@ file B Long
//@ header
package kotlin

//@ body
//@ only Int
int
//@ else
other
//@ end
//@ except Double
{{T}}
//@ end

"""
        self.assertEqual(dict(census.expand(template, Path("dir/Types.kt.tmpl"))), {
            Path("dir/A.kt"): "package kotlin\n\nint\nInt\n\nother\n",
            Path("dir/B.kt"): "package kotlin\n\nother\nLong\n",
        })
        for bad in ("//@ unknown", "//@ only Int", "val t = {{other}}", "//@ end"):
            with self.assertRaises(ValueError):
                list(census.expand(template + bad, Path("Types.kt.tmpl")))


class Overloads(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.path = "jvm/kotlin/collections/A.kt"
        code = b"""package kotlin.collections
fun Iterable<Int>.average(): Double = 1.0
fun Iterable<Int>.sum(): Int = 1
fun Iterable<UByte>.sum(): UInt = 1u
fun List<Int?>.sum(): Int = 1
fun <T> Iterable<T>.fold(vararg x: T, f: (T, Int) -> String = { _, _ -> "" }) {}
private class C(val x: Int) {
    fun f() { fun local() {} }
}
"""
        native = code.replace(b"1.0", b"2.0").replace(b"Int = 1\n", b"Int = 1 // comment\n")
        inputs = b"".join(path.encode() + b"\t" + base64.b64encode(text) + b"\n"
                          for path, text in ((cls.path, code), ("kotlin/A.kt", native)))
        cls.sources, cls.methods, _ = census.extract(census.toolchain(None), inputs, None)
        cls.rows = census.inventory({cls.path: {}}, cls.sources, cls.methods, None)

    def find(self, name, receiver=""):
        (row,) = [r for r in self.rows if r["name"] == name and r["receiver_key"] == receiver]
        return row

    def test_key_includes_nullable_type_vararg_lambda_and_scope(self):
        self.assertEqual(self.find("sum", "List<Int?>")["category"], "needs-review")
        self.assertEqual(self.find("fold", "Iterable<#0>")["argument_key"],
                         "vararg #0;Function2<#0,Int,String>")
        self.assertEqual(self.find("x")["owner"], "C")
        self.assertEqual(self.find("f")["category"], "inline-only-or-nonpublic")
        self.assertNotIn("local", [row["name"] for row in self.rows])

    def test_body_evidence_is_separate_from_contract(self):
        self.assertEqual(self.find("average", "Iterable<Int>")["source_comparison"], "different-body-tokens")
        for typ in ("Int", "UByte"):
            row = self.find("sum", f"Iterable<{typ}>")
            self.assertEqual(row["category"], "same-pure-contract")
            self.assertEqual(row["source_comparison"], "same-body-tokens")
            self.assertIsNone(row["provider"])

    def test_stock_method_and_missing_ambiguous_changed_peers(self):
        row = self.find("average", "Iterable<Int>")
        self.assertEqual(row["method_comparison"], "not-measured")
        (stock,) = [census.Method(**match) for match in row["stock"]]
        self.assertEqual(stock.facade, "kotlin/collections/CollectionsKt")
        self.assertEqual(stock.jvm_name, "averageOfInt")
        self.assertEqual(stock.descriptor, "(Ljava/lang/Iterable;)D")
        self.assertIn("Ljava/lang/Integer;", stock.generic_signature)
        self.assertEqual(census.compare([stock], [stock]), ("equal-selected-fields", []))
        self.assertEqual(census.compare([stock], [stock, stock])[0], "ambiguous")
        self.assertEqual(census.compare([stock], [])[0], "no-provider-shape-match")
        for key in ("facade", "generic_signature", "inline", "result"):
            other = stock._replace(**{key: "changed"})
            self.assertEqual(census.compare([stock], [other]), ("different-fields", [key]))
        self.assertEqual(census.compare([stock], [stock._replace(access_hex="a")])[1], ["access_or_static"])


if __name__ == "__main__":
    unittest.main()
