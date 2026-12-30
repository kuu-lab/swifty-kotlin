#!/usr/bin/env python3
"""Check Kotlin runtime class/member references without an official Kotlin JAR.

This is a static linkage check. Execution tests remain necessary to verify
behavior and virtual dispatch, especially implementations of JDK interfaces.
"""
import argparse
import os
from dataclasses import dataclass
from pathlib import Path
import re
import struct
import subprocess
from functools import lru_cache
import sys
import zipfile


@dataclass
class ClassInfo:
    name: str
    parents: list[str]
    methods: set[tuple[str, str]]
    fields: set[tuple[str, str]]
    classes: set[str]
    members: list[tuple[int, str, str, str]]
    noninherited_interface_methods: set[tuple[str, str]]
    is_interface: bool


class Reader:
    def __init__(self, data):
        self.data = data
        self.offset = 0

    def take(self, size):
        if size < 0 or size > len(self.data) - self.offset:
            raise ValueError("Truncated class file")
        result = self.data[self.offset:self.offset + size]
        self.offset += size
        return result

    def skip(self, size):
        if size < 0 or size > len(self.data) - self.offset:
            raise ValueError("Truncated class file")
        self.offset += size

    def u1(self):
        return self.take(1)[0]

    def u2(self):
        return struct.unpack(">H", self.take(2))[0]

    def u4(self):
        return struct.unpack(">I", self.take(4))[0]


def decode_constant_utf8(data):
    # CONSTANT_Utf8 uses Java modified UTF-8: NUL is encoded as C0 80
    # and supplementary characters as pairs of encoded UTF-16 surrogates.
    # Preserve isolated surrogate code units in string/metadata constants.
    ascii_only = data.isascii()
    text = (data.decode("ascii") if ascii_only else
            data.replace(b"\xc0\x80", b"\x00").decode("utf-8", errors="surrogatepass"))
    # JVM modified UTF-8 excludes raw NUL and standard four-byte forms.
    # Check after decoding so other malformed-sequence errors are unchanged,
    # and before combining the valid encoded UTF-16 surrogate units.
    if b"\x00" in data:
        raise ValueError("Invalid modified UTF-8 constant: raw NUL byte")
    if ascii_only:
        return text
    if re.search(rb"[\xf0-\xff]", data):
        raise ValueError("Invalid modified UTF-8 constant: four-byte UTF-8 sequence")
    return text.encode("utf-16-le", errors="surrogatepass").decode("utf-16-le", errors="surrogatepass")


def read_class(data):
    r = Reader(data)
    if r.u4() != 0xCAFEBABE:
        raise ValueError("Invalid class magic")
    r.skip(4)
    pool = [None] * r.u2()
    index = 1
    while index < len(pool):
        tag = r.u1()
        if tag == 1:
            pool[index] = (tag, decode_constant_utf8(r.take(r.u2())))
        elif tag in (3, 4):
            r.skip(4)
        elif tag in (5, 6):
            r.skip(8)
            index += 1
        elif tag in (7, 8, 16, 19, 20):
            pool[index] = (tag, r.u2())
        elif tag in (9, 10, 11, 12, 17, 18):
            pool[index] = (tag, r.u2(), r.u2())
        elif tag == 15:
            r.skip(3)
        else:
            raise ValueError(f"Unsupported constant pool tag {tag}")
        index += 1

    def utf8(index):
        return pool[index][1]

    def classname(index):
        return utf8(pool[index][1])

    descriptors = set()
    signature_error = None

    def annotation():
        descriptors.add(utf8(r.u2()))
        for _ in range(r.u2()):
            r.u2()
            element_value()

    def element_value():
        tag = chr(r.u1())
        if tag == "e":
            descriptors.add(utf8(r.u2()))
            r.u2()
        elif tag == "c":
            descriptors.add(utf8(r.u2()))
        elif tag == "@":
            annotation()
        elif tag == "[":
            for _ in range(r.u2()):
                element_value()
        elif tag in "BCDFIJSZs":
            r.u2()
        else:
            raise ValueError(f"Invalid annotation element tag {tag}")

    def type_annotation():
        # JVMS type_annotation target_info has a target-dependent width.
        # After target_info and type_path, the ordinary annotation layout
        # carries the descriptor and element values.
        target = r.u1()
        if target in (0x00, 0x01, 0x16):
            r.skip(1)
        elif target in (0x10, 0x11, 0x12, 0x17, 0x42, 0x43, 0x44, 0x45, 0x46):
            r.skip(2)
        elif target in (0x13, 0x14, 0x15):
            pass
        elif target in (0x40, 0x41):
            r.skip(6 * r.u2())
        elif 0x47 <= target <= 0x4b:
            r.skip(3)
        else:
            raise ValueError(f"Invalid type annotation target {target:#x}")
        r.skip(2 * r.u1())
        annotation()

    def attributes():
        nonlocal signature_error
        seen_signature = False
        for _ in range(r.u2()):
            attribute = utf8(r.u2())
            length = r.u4()
            end = length + r.offset
            if attribute == "Record":
                # Record components can have annotations/signatures that
                # are not copied to the synthesized field or accessor.
                for _ in range(r.u2()):
                    r.u2()  # component name
                    descriptors.add(utf8(r.u2()))
                    attributes()
            elif attribute == "Signature":
                if signature_error is None:
                    if length != 2:
                        signature_error = "Invalid Signature attribute length"
                    elif seen_signature:
                        signature_error = "Duplicate Signature attribute"
                seen_signature = True
                descriptors.add(utf8(r.u2()))
            elif attribute in ("RuntimeVisibleAnnotations", "RuntimeInvisibleAnnotations"):
                for _ in range(r.u2()):
                    annotation()
            elif attribute in ("RuntimeVisibleParameterAnnotations", "RuntimeInvisibleParameterAnnotations"):
                for _ in range(r.u1()):
                    for _ in range(r.u2()):
                        annotation()
            elif attribute == "AnnotationDefault":
                element_value()
            elif attribute in ("RuntimeVisibleTypeAnnotations", "RuntimeInvisibleTypeAnnotations"):
                for _ in range(r.u2()):
                    type_annotation()
            elif attribute == "Code":
                r.skip(4)  # max_stack, max_locals
                r.skip(r.u4())
                r.skip(8 * r.u2())  # exception table
                attributes()  # includes code-local type annotations
            if r.offset > end:
                raise ValueError("Invalid attribute size")
            r.skip(end - r.offset)

    is_interface = bool(r.u2() & 0x0200)  # ACC_INTERFACE
    name = classname(r.u2())
    superclass = r.u2()
    parents = ([classname(superclass)] if superclass else [])
    parents += [classname(r.u2()) for _ in range(r.u2())]

    noninherited = set()
    duplicate_member = None

    def declarations(kind, interface_methods=False):
        nonlocal duplicate_member
        result = set()
        for _ in range(r.u2()):
            flags = r.u2()
            member_name, descriptor = utf8(r.u2()), utf8(r.u2())
            if duplicate_member is None and (member_name, descriptor) in result:
                duplicate_member = (kind, member_name, descriptor)
            result.add((member_name, descriptor))
            # Static and private interface methods are not inherited by
            # implementing classes or subinterfaces.
            if interface_methods and flags & (0x0008 | 0x0002):
                noninherited.add((member_name, descriptor))
            descriptors.add(descriptor)
            attributes()
        return result

    fields = declarations("field")
    methods = declarations("method", is_interface)
    attributes()
    if r.offset != len(data):
        raise ValueError(f"Trailing data after class file {name}")
    references = set()
    members = []
    for entry in pool:
        if entry is None:
            continue
        if entry[0] == 7:
            value = utf8(entry[1])
            if value.startswith("["):
                descriptors.add(value)
            else:
                references.add(value)
        if entry[0] == 12:
            descriptors.add(utf8(entry[2]))
        elif entry[0] == 16:
            descriptors.add(utf8(entry[1]))
        if entry[0] in (9, 10, 11):
            pair = pool[entry[2]]
            members.append((entry[0], classname(entry[1]), utf8(pair[1]), utf8(pair[2])))
    for descriptor in descriptors:
        references.update(re.findall(r"L(kotlin/[^;<>()\[\s]+)(?=[;<])", descriptor))
    # Preserve existing parse/descriptor errors before rejecting a duplicate
    # declaration in an otherwise successfully consumed class file.
    if duplicate_member is not None:
        kind, member_name, descriptor = duplicate_member
        raise ValueError(f"Duplicate {kind} declaration {member_name}{descriptor} in class {name}")
    # Defer the new Signature validation until existing parse and descriptor
    # checks have completed, including the prior duplicate declaration guard.
    if signature_error is not None:
        raise ValueError(f"{signature_error} in class {name}")
    return ClassInfo(name, parents, methods, fields, references, members, noninherited, is_interface)


def class_at_entry(data, entry, artifact):
    info = read_class(data)
    expected = info.name + ".class"
    if entry != expected:
        raise ValueError(f"{artifact}: class entry {entry!r} does not match binary name {expected!r}")
    return info


def classes_in(path):
    if path.is_dir():
        def fail_discovery(error):
            raise error

        # Unlike rglob, report an unreadable subtree rather than silently
        # validating only the visible part of the class directory.
        paths = sorted(
            Path(directory) / name
            for directory, dirs, files in os.walk(path, onerror=fail_discovery)
            for name in dirs + files
            if os.path.normcase(name).endswith(".class")
        )
        return [class_at_entry(p.read_bytes(), p.relative_to(path).as_posix(), path)
                for p in paths]
    with zipfile.ZipFile(path) as archive:
        names = sorted(name for name in archive.namelist()
                       if name.endswith(".class") and not name.startswith("META-INF/"))
        previous = None
        for name in names:
            if name == previous:
                raise ValueError(f"{path}: duplicate class entry {name!r}")
            previous = name
        return [class_at_entry(archive.read(name), name, path) for name in names]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifacts", nargs="+", type=Path, help="Own stdlib JAR and optional generated/consumer JARs or class directories")
    args = parser.parse_args()
    classes = {}
    for index, path in enumerate(args.artifacts):
        artifact_classes = classes_in(path)
        if not artifact_classes:
            print(f"error: no classes found in JVM artifact {path}", file=sys.stderr)
            return 1
        if index == 0 and not any(info.name.startswith("kotlin/") for info in artifact_classes):
            print(f"error: no Kotlin runtime classes in own stdlib artifact {path}", file=sys.stderr)
            return 1
        for info in artifact_classes:
            # Match Java classpath precedence.
            classes.setdefault(info.name, info)
    @lru_cache(maxsize=None)
    def foreign_class(owner):
        # Resolve inherited JDK members rather than assuming that every member
        # exists on an external superclass. No Kotlin library enters this path.
        if not owner.startswith(("java/", "javax/")):
            return None
        result = subprocess.run(["javap", "-s", "-p", owner.replace("/", ".")], capture_output=True, text=True)
        if result.returncode:
            return None
        methods, fields, parents = set(), set(), []
        noninherited = set()
        is_interface = False
        previous = ""
        for line in result.stdout.splitlines():
            line = line.strip()
            if line.endswith("{"):
                header = line
                is_interface = bool(re.search(r"\binterface\b", header))
                while re.search(r"<[^<>]*>", header):
                    header = re.sub(r"<[^<>]*>", "", header)
                for clause in re.findall(r"(?:extends|implements) (.*?)(?= implements |\{|$)", header):
                    parents.extend(value.strip().replace(".", "/") for value in clause.split(","))
            if line.startswith("descriptor:"):
                descriptor = line.split(":", 1)[1].strip()
                if "(" in previous:
                    name = previous.split("(", 1)[0].split()[-1]
                    if name == owner.replace("/", "."):
                        name = "<init>"
                    methods.add((name, descriptor))
                    if is_interface and {"static", "private"}.intersection(previous.split()):
                        noninherited.add((name, descriptor))
                else:
                    fields.add((previous.rstrip(";").split()[-1], descriptor))
            if line and not line.startswith("descriptor:"):
                previous = line
        if not parents and owner != "java/lang/Object":
            parents.append("java/lang/Object")
        return ClassInfo(owner, parents, methods, fields, set(), [], noninherited, is_interface)

    def contains(owner, name, descriptor, field=False, seen=None, inherited=False):
        seen = set() if seen is None else seen
        if owner in seen:
            return False
        seen.add(owner)
        info = classes.get(owner) or foreign_class(owner)
        if info is None:
            return False
        if (name, descriptor) in (info.fields if field else info.methods):
            if field or not inherited or (name, descriptor) not in info.noninherited_interface_methods:
                return True
        if name == "<init>":
            return False
        return any(contains(parent, name, descriptor, field, seen, inherited=True) for parent in info.parents)

    # Cache only complete top-level lookups. Recursive calls share a traversal
    # seen set, so caching those partial results would change resolution.
    @lru_cache(maxsize=4096)
    def contains_reference(owner, name, descriptor, field):
        return contains(owner, name, descriptor, field)

    failures = set()
    references = 0
    for info in classes.values():
        for name in info.classes:
            if name.startswith("kotlin/") and name not in classes:
                failures.add(f"{info.name}: missing class {name}")
        for tag, owner, name, descriptor in info.members:
            if not owner.startswith("kotlin/") and owner not in classes:
                continue
            references += 1
            if owner not in classes:
                failures.add(f"{info.name}: missing class {owner}")
            elif tag in (10, 11) and classes[owner].is_interface != (tag == 11):
                expected = "interface" if tag == 11 else "class"
                failures.add(f"{info.name}: method reference expects {expected} {owner}.{name}{descriptor}")
            elif not contains_reference(owner, name, descriptor, tag == 9):
                failures.add(f"{info.name}: missing {'field' if tag == 9 else 'method'} {owner}.{name}{descriptor}")
    for failure in sorted(failures):
        print(failure, file=sys.stderr)
    print(f"Checked {len(classes)} classes and {references} member references; {len(failures)} unresolved references.")
    return bool(failures)


if __name__ == "__main__":
    sys.exit(main())
