#!/usr/bin/env python3
"""String Catalog tooling for the app (APP-7, PLAN-app7 D3, D4, §5). Python 3 standard library only; runs on Linux.

The zh-Hans source text lives in Swift, at the call site: `L10n.string("key", "源文", .int(n), .str(s))`.
The catalog App/Localization/Localizable.xcstrings is maintained by this script, not by Xcode.

Commands
  check [--release [--lang L,…]]
                                gate (CI Core job): catalog schema, every key in every language of
                                scripts/l10n-languages.txt, placeholders vs the Swift call, code <-> catalog sync,
                                no stale keys, plural rules, text left over in another script, CJK / Text("…")
                                lints. --release also fails on needs_review; with --lang only on that of the named
                                languages (every other check still covers all languages).
  sync                          write the zh-Hans values from the Swift sources, add new keys, mark the other
                                languages needs_review when a source changed, delete unused keys, normalise JSON.
  table [--csv P] [--md P] [--lang L,…]
                                review table generated from the catalog: key, zh-Hans, one column per language (default:
                                all of l10n-languages.txt; any code is accepted, an unknown one gives an empty column
                                to draft in), note.
  import FILE.csv [--state S]   set values from a table with a `key` column and language columns (default state
                                needs_review), plurals included, in the format `table` writes (below). A cell equal to
                                the catalog is left alone, state included, unless --state is given. The zh-Hans and
                                note columns are ignored; any other unknown column is an error. Nothing is written when
                                there is an error.
  approve --lang L,…            after KT's approval: needs_review -> translated for every text of these languages, in
                                both catalogs.
  set KEY --lang L VALUE [--state S]
  add-language CODE             add CODE to l10n-languages.txt and an empty `new` entry to every key.

Placeholders: only `%lld` (Swift Int, `.int`) and `%@` (Swift String, `.str`), positional (`%1$lld`) when a key
has more than one argument; `%%` is a literal percent sign. Plurals: `variations.plural` (one argument) or
`substitutions` (`%#@name@`, Xcode's format for several arguments). The rules per language are in PLURAL_RULES.
In a table cell a plural is one line per category: `[one] …` / `[other] …` for `variations`; for `substitutions` the
text first, then `[name one] …` / `[name other] …`.

Terms and grammar rules for translators: docs/l10n-glossary.md. Tests of this script: scripts/test_l10n.py.
"""
import csv
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "App", "Localization", "Localizable.xcstrings")
INFOPLIST = os.path.join(ROOT, "App", "Localization", "InfoPlist.xcstrings")
LANGS_FILE = os.path.join(ROOT, "scripts", "l10n-languages.txt")
APP_DIR = os.path.join(ROOT, "App")
CORE_DIR = os.path.join(ROOT, "Sources")
SOURCE_LANG = "zh-Hans"
STATES = ("new", "translated", "needs_review", "stale")
PLURAL_CATEGORIES = ("zero", "one", "two", "few", "many", "other")
INFOPLIST_KEYS = ("CFBundleDisplayName", "NSPhotoLibraryAddUsageDescription")
# String literals in App/ that may contain CJK although they are not catalog sources (PLAN-app7 §5.5).
ALLOWED_CJK_LITERALS = {"\\u{2764}\\u{FE0F}兽王"}

CJK_RE = re.compile("[\u3000-\u303f\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\uff00-\uffef]")
# Plural categories an entry with plurals must have, per language; () = the language has no plural forms, so entries
# must be plain text. Every language of l10n-languages.txt needs a rule. (CLDR also has `many` for es and fr, for
# millions; the app never shows such counts, and a missing category falls back to `other`.)
PLURAL_RULES = {
    "zh-Hans": ("other",),
    "zh-Hant": ("other",),
    "en": ("one", "other"),
    "de": ("one", "other"),
    "es": ("one", "other"),
    "fr": ("one", "other"),
    "ja": (),
    "ko": (),
}
# Languages whose `one` also covers 0: that branch must show the number, never a fixed "1".
ONE_COVERS_ZERO = ("fr",)
HAN_RE = re.compile("[\u3005\u3007\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\U00020000-\U0003ffff]")
# Any Chinese, Japanese or Korean text: Han, kana, bopomofo, hangul, CJK punctuation, full-width forms.
EAST_ASIAN_RE = re.compile("[\u1100-\u11ff\u2e80-\u9fff\ua960-\ua97f\uac00-\ud7ff\uf900-\ufaff\ufe30-\ufe4f"
                           "\uff00-\uffef\U00020000-\U0003ffff]")
# Jōyō kanji that JIS X 0208 lacks.
JOYO_BEYOND_JIS = "塡剝頰\U00020b9f"
# One plural line of a table cell (see `display`): category, or substitution name and category.
PLURAL_LINE_RE = re.compile(r"\[(?:([A-Za-z0-9_]+) )?(%s)\] (.*)" % "|".join(PLURAL_CATEGORIES))
SPEC_RE = re.compile(r"%(?:(\d+)\$)?(#@[A-Za-z0-9_]+@|[-+ #0]*\d*(?:\.\d+)?(?:hh|h|ll|l|q|z|t|j)?[A-Za-z@%])")


class Problems:
    def __init__(self):
        self.errors = []
        self.warnings = []
        self.warnings_by_lang = {}

    def error(self, msg):
        self.errors.append(msg)

    def warn(self, msg, lang):
        self.warnings.append(msg)
        self.warnings_by_lang[lang] = self.warnings_by_lang.get(lang, 0) + 1


# ---------------------------------------------------------------------------------------------- command line

def usage_error(msg):
    print("l10n: " + msg, file=sys.stderr)
    sys.exit(2)


def take_option(argv, name):
    """Removes `name VALUE` from argv and returns VALUE; None when the option is absent."""
    if name not in argv:
        return None
    i = argv.index(name)
    if i + 1 == len(argv) or argv[i + 1].startswith("--"):
        usage_error("%s needs a value" % name)
    value = argv[i + 1]
    del argv[i:i + 2]
    return value


def take_langs(argv):
    """Removes `--lang L,…` from argv and returns the codes; None when the option is absent."""
    value = take_option(argv, "--lang")
    if value is None:
        return None
    langs = [code for code in re.split(r"[,\s]+", value) if code]
    if not langs:
        usage_error("--lang needs at least one language")
    return langs


def require_listed(langs):
    unknown = [code for code in langs if code not in read_languages()]
    if unknown:
        usage_error("not in scripts/l10n-languages.txt: %s" % " ".join(unknown))


def no_more_arguments(argv):
    if argv:
        usage_error("unexpected arguments: %s" % " ".join(argv))


# ---------------------------------------------------------------------------------------------- Swift scanning

def swift_files(base):
    out = []
    for d, _, files in os.walk(base):
        for f in files:
            if f.endswith(".swift"):
                out.append(os.path.join(d, f))
    return sorted(out)


def decode_swift_literal(raw):
    """Value of the body of a one-line Swift string literal; None if it interpolates."""
    out = []
    i = 0
    while i < len(raw):
        ch = raw[i]
        if ch != "\\":
            out.append(ch)
            i += 1
            continue
        nxt = raw[i + 1] if i + 1 < len(raw) else ""
        if nxt == "(":
            return None
        if nxt == "u" and i + 2 < len(raw) and raw[i + 2] == "{":
            end = raw.index("}", i)
            out.append(chr(int(raw[i + 3:end], 16)))
            i = end + 1
            continue
        out.append({"n": "\n", "t": "\t", "r": "\r", "0": "\0", "\\": "\\", "\"": "\"", "'": "'"}.get(nxt, nxt))
        i += 2
    return "".join(out)


def tokenize(text):
    """Yields (kind, start, end, body) for comments ('comment') and string literals ('string', body = raw text
    between the quotes, interpolations included). Handles nested interpolation and multi-line literals."""
    i = 0
    n = len(text)
    while i < n:
        if text.startswith("//", i):
            j = text.find("\n", i)
            j = n if j < 0 else j
            yield ("comment", i, j, text[i:j])
            i = j
        elif text.startswith("/*", i):
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            yield ("comment", i, j, text[i:j])
            i = j
        elif text[i] == "\"":
            j = skip_string(text, i)
            quote = 3 if text.startswith("\"\"\"", i) else 1
            yield ("string", i, j, text[i + quote:j - quote])
            i = j
        else:
            i += 1


def skip_string(text, i):
    """Index after the string literal starting at i."""
    if text.startswith("\"\"\"", i):
        j = i + 3
        while True:
            if text.startswith("\"\"\"", j):
                return j + 3
            if text[j] == "\\":
                if text[j + 1] == "(":
                    j = skip_interpolation(text, j + 2)
                    continue
                j += 2
                continue
            j += 1
    j = i + 1
    while True:
        ch = text[j]
        if ch == "\\":
            if text[j + 1] == "(":
                j = skip_interpolation(text, j + 2)
                continue
            j += 2
            continue
        if ch == "\"":
            return j + 1
        if ch == "\n":
            raise ValueError("unterminated string literal at offset %d" % i)
        j += 1


def skip_interpolation(text, j):
    depth = 1
    while depth:
        ch = text[j]
        if ch == "\"":
            j = skip_string(text, j)
            continue
        if ch == "(":
            depth += 1
        elif ch == ")":
            depth -= 1
        j += 1
    return j


def line_of(text, offset):
    return text.count("\n", 0, offset) + 1


def split_call_args(text, start):
    """Arguments of the call whose '(' is at text[start]; returns (args as (start, end) spans, index after ')')."""
    depth = 0
    j = start
    args = []
    arg_start = start + 1
    while True:
        ch = text[j]
        if ch == "\"":
            j = skip_string(text, j)
            continue
        if text.startswith("//", j):
            j = text.index("\n", j)
            continue
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
            if depth == 0:
                args.append((arg_start, j))
                return args, j + 1
        elif ch == "," and depth == 1:
            args.append((arg_start, j))
            arg_start = j + 1
        j += 1


CALL_RE = re.compile(r"\bL10n\.string\(")
ENCLOSING_RE = re.compile(r"^\s*(?:@\w+\s+)*(?:(?:private|fileprivate|internal|public|nonisolated)\s+)*"
                          r"(?:static\s+)?func\s+([A-Za-z_][A-Za-z0-9_]*)"
                          r"|^\s*(?:(?:private|fileprivate|internal|public)\s+)*static\s+(?:var|let)\s+([A-Za-z_][A-Za-z0-9_]*)"
                          r"|^\s*case\s+(\.[A-Za-z_][A-Za-z0-9_]*(?:\s*,\s*\.[A-Za-z_][A-Za-z0-9_]*)*|\(.*\))\s*:")


class Call:
    def __init__(self, path, line, key, source, kinds, where):
        self.path = path
        self.line = line
        self.key = key
        self.source = source
        self.kinds = kinds
        self.where = where

    def loc(self):
        return "%s:%d" % (os.path.relpath(self.path, ROOT), self.line)


def scan_swift(problems):
    """All `L10n.string` calls under App/ and the spans of their source literals."""
    calls = []
    source_spans = {}
    for path in swift_files(APP_DIR):
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        skip = [(a, b) for kind, a, b, _ in tokenize(text)]
        spans = []
        for m in CALL_RE.finditer(text):
            if any(a <= m.start() < b for a, b in skip):
                continue
            line = line_of(text, m.start())
            loc = "%s:%d" % (os.path.relpath(path, ROOT), line)
            if text[m.start() - 1:m.start()] in ("\"", "\\"):
                continue
            # The definition `static func string(` in L10n.swift is not a call.
            try:
                args, _ = split_call_args(text, m.end() - 1)
            except (ValueError, IndexError):
                problems.error("%s: cannot parse L10n.string call" % loc)
                continue
            texts = [text[a:b].strip() for a, b in args]
            if len(texts) < 2 or not texts[0].startswith("\"") or not texts[1].startswith("\""):
                problems.error("%s: L10n.string needs a literal key and a literal zh-Hans source" % loc)
                continue
            lit = []
            for k in (0, 1):
                a, b = args[k]
                off = a + (len(text[a:b]) - len(text[a:b].lstrip()))
                end = skip_string(text, off)
                if text[end:b].strip():
                    problems.error("%s: argument %d must be one string literal (no concatenation)" % (loc, k + 1))
                    lit = None
                    break
                if text.startswith("\"\"\"", off):
                    problems.error("%s: multi-line literals are not allowed in L10n.string" % loc)
                    lit = None
                    break
                value = decode_swift_literal(text[off + 1:end - 1])
                if value is None:
                    problems.error("%s: argument %d interpolates; pass values as .int / .str" % (loc, k + 1))
                    lit = None
                    break
                lit.append(value)
                if k == 1:
                    spans.append((off, end))
            if lit is None:
                continue
            kinds = []
            for t in texts[2:]:
                if t.startswith(".int("):
                    kinds.append("lld")
                elif t.startswith(".str("):
                    kinds.append("@")
                else:
                    problems.error("%s: argument %r is not .int(...) or .str(...)" % (loc, t[:30]))
            where = enclosing(text, m.start())
            calls.append(Call(path, line, lit[0], lit[1], kinds, where))
        source_spans[path] = spans
    return calls, source_spans


def enclosing(text, offset):
    """Name of the enclosing declaration (`func x`, `static var x`) and the nearest `case …:` inside it, for
    translator comments."""
    lines = text[:offset].split("\n")
    case = None
    for ln in reversed(lines):
        m = ENCLOSING_RE.match(ln)
        if not m:
            continue
        if m.group(3):
            if case is None:
                case = m.group(3).strip()
            continue
        name = m.group(1) or m.group(2)
        return name + (" " + case if case else "")
    return case or ""


def lint_literals(source_spans, problems):
    """CJK only in L10n.string sources (App) and nowhere in Core literals; no Text/Label/Button("literal")."""
    for path in swift_files(APP_DIR):
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        rel = os.path.relpath(path, ROOT)
        allowed = source_spans.get(path, [])
        for kind, a, b, body in tokenize(text):
            if kind != "string":
                continue
            if any(a == x and b == y for x, y in allowed):
                continue
            if CJK_RE.search(body) and body not in ALLOWED_CJK_LITERALS:
                problems.error("%s:%d: CJK in a string literal outside L10n.string: %r"
                               % (rel, line_of(text, a), body[:40]))
        masked = mask_comments(text)
        for m in re.finditer(r"\b(Text|Label|Button)\(\s*\"", masked):
            problems.error("%s:%d: %s(\"…\") with literal text (use S / L10n, or Text(verbatim:))"
                           % (rel, line_of(text, m.start()), m.group(1)))
    for path in swift_files(CORE_DIR):
        with open(path, encoding="utf-8") as fh:
            text = fh.read()
        for kind, a, b, body in tokenize(text):
            if kind == "string" and CJK_RE.search(body):
                problems.error("%s:%d: CJK in a Core string literal (Core is fact-only, PLAN-app7 D7)"
                               % (os.path.relpath(path, ROOT), line_of(text, a)))


def mask_comments(text):
    chars = list(text)
    for kind, a, b, _ in tokenize(text):
        if kind == "comment":
            for k in range(a, b):
                if chars[k] != "\n":
                    chars[k] = " "
    return "".join(chars)


# ---------------------------------------------------------------------------------------------- formats

def parse_specs(value, where, problems):
    """{position: kind} of a format string (kind 'lld' or '@'); substitutions `%#@name@` are returned under the
    key '#name' (they take no argument position of their own). None after an error."""
    specs = {}
    plain = 0
    positional = 0
    for m in SPEC_RE.finditer(value):
        pos, body = m.group(1), m.group(2)
        if body == "%":
            continue
        if body.startswith("#@"):
            specs["#" + body[2:-1]] = "sub"
            continue
        if body not in ("lld", "@"):
            problems.error("%s: unsupported specifier %r (only %%lld, %%@, %%%%)" % (where, m.group(0)))
            return None
        if pos:
            positional += 1
            p = int(pos)
        else:
            plain += 1
            p = plain
        if p in specs and specs[p] != body:
            problems.error("%s: argument %d used as %s and %s" % (where, p, specs[p], body))
            return None
        specs[p] = body
    if plain and positional:
        problems.error("%s: mixes positional and plain specifiers" % where)
        return None
    if plain > 1:
        problems.error("%s: several arguments need positional specifiers (%%1$lld, %%2$@)" % where)
        return None
    if re.search(r"%arg\b", value):
        problems.error("%s: %%arg outside a substitution" % where)
        return None
    return specs


def strip_arg(value):
    return re.sub(r"%arg\b", "", value)


def unit_values(loc):
    """(label, stringUnit dict) pairs of one localization, variants included."""
    out = []
    if "stringUnit" in loc:
        out.append(("", loc["stringUnit"]))
    plural = loc.get("variations", {}).get("plural", {})
    for cat, v in plural.items():
        out.append(("plural." + cat, v.get("stringUnit", {})))
    for name, sub in loc.get("substitutions", {}).items():
        for cat, v in sub.get("variations", {}).get("plural", {}).items():
            out.append(("sub.%s.%s" % (name, cat), v.get("stringUnit", {})))
    return out


def wrong_script(lang, value):
    """(what the language must not contain, the offending characters) for text left over from another language; None
    when clean. The Chinese languages have no such check."""
    if lang in ("en", "de", "es", "fr"):
        what, found = "Chinese, Japanese or Korean characters", EAST_ASIAN_RE.findall(value)
    elif lang == "ko":
        what, found = "Han characters", HAN_RE.findall(value)
    elif lang == "ja":
        # Catches most, not all, leftover Chinese: many simplified forms (国, 会, 学) are Japanese characters too.
        what = "Han characters outside the Japanese character set"
        found = [ch for ch in HAN_RE.findall(value) if not is_japanese_kanji(ch)]
    else:
        return None
    return (what, "".join(sorted(set(found)))) if found else None


def is_japanese_kanji(ch):
    if ch in JOYO_BEYOND_JIS:
        return True
    try:
        ch.encode("shift_jis")  # Python's shift_jis is JIS X 0201 + JIS X 0208.
    except UnicodeEncodeError:
        return False
    return True


def check_plural_categories(where, lang, categories, problems):
    required = PLURAL_RULES.get(lang, ("other",))
    if not required:
        return  # Reported once per entry by check_localization.
    if set(categories) - set(PLURAL_CATEGORIES) or set(required) - set(categories):
        problems.error("%s: plural categories %s (need %s)" % (where, sorted(categories), " and ".join(required)))


def check_localization(key, lang, loc, kinds, problems, release):
    """Schema, states, script, plural rules, placeholder agreement with the Swift argument kinds."""
    where = "%s [%s]" % (key, lang)
    expected = {i + 1: k for i, k in enumerate(kinds)}
    allowed_fields = {"stringUnit", "variations", "substitutions"}
    extra = set(loc) - allowed_fields
    if extra:
        problems.error("%s: unknown fields %s" % (where, sorted(extra)))
    units = unit_values(loc)
    if not units:
        problems.error("%s: no stringUnit" % where)
        return
    for label, unit in units:
        w = where + (" " + label if label else "")
        state = unit.get("state")
        value = unit.get("value")
        if state not in STATES:
            problems.error("%s: state %r" % (w, state))
        if not isinstance(value, str) or value == "":
            problems.error("%s: empty value" % w)
        else:
            wrong = wrong_script(lang, value)
            if wrong:
                problems.error("%s: must not contain %s: %s" % (w, wrong[0], wrong[1]))
        if state == "new":
            problems.error("%s: state new (not translated yet)" % w)
        elif state == "stale":
            problems.error("%s: state stale" % w)
        elif state == "needs_review":
            if release:
                problems.error("%s: needs_review" % w)
            else:
                problems.warn("%s: needs_review" % w, lang)
    plural = loc.get("variations", {}).get("plural")
    subs = loc.get("substitutions", {})
    if "variations" in loc and set(loc["variations"]) != {"plural"}:
        problems.error("%s: only plural variations are supported" % where)
    if PLURAL_RULES.get(lang) == () and ("variations" in loc or "substitutions" in loc):
        problems.error("%s: this language has no plural forms, use plain text" % where)
    if plural is not None:
        if "stringUnit" in loc:
            problems.error("%s: both stringUnit and plural variations" % where)
        check_plural_categories(where, lang, plural, problems)
        ints = [p for p, k in expected.items() if k == "lld"]
        if len(expected) != 1 or len(ints) != 1:
            problems.error("%s: top-level plural only for a key with exactly one .int argument; use substitutions"
                           % where)
        for cat, v in plural.items():
            shows_number = cat == "other" or (cat == "one" and lang in ONE_COVERS_ZERO)
            compare_specs(where + " plural." + cat, v.get("stringUnit", {}).get("value", ""), expected,
                          problems, may_omit=not shows_number)
        return
    value = loc.get("stringUnit", {}).get("value", "")
    specs = parse_specs(value, where, problems)
    if specs is None:
        return
    names = {p[1:]: p for p in specs if isinstance(p, str)}
    for name in names:
        if name not in subs:
            problems.error("%s: substitution %s missing" % (where, name))
    for name, sub in subs.items():
        w = "%s sub.%s" % (where, name)
        if name not in names:
            problems.error("%s: substitution not used in the value" % w)
            continue
        argnum = sub.get("argNum")
        fmt = sub.get("formatSpecifier")
        if not isinstance(argnum, int) or expected.get(argnum) != "lld" or fmt != "lld":
            problems.error("%s: argNum %r / formatSpecifier %r must name an .int argument" % (w, argnum, fmt))
        cats = sub.get("variations", {}).get("plural", {})
        check_plural_categories(w, lang, cats, problems)
        if lang in ONE_COVERS_ZERO and "one" in cats:
            shown = {cat: re.search(r"%arg\b", cats[cat].get("stringUnit", {}).get("value", "")) for cat in cats}
            if shown.get("other") and not shown["one"]:
                problems.error("%s.one: must keep %%arg, this branch also covers 0" % w)
        for cat, v in cats.items():
            text = v.get("stringUnit", {}).get("value", "")
            sp = parse_specs(strip_arg(text), w + "." + cat, problems)
            if sp is None:
                continue
            for p, k in sp.items():
                if isinstance(p, str) or expected.get(p) != k:
                    problems.error("%s.%s: argument %s %s does not match the Swift call" % (w, cat, p, k))
    # Every rendered text (the value with one plural branch chosen per substitution) must use every argument of the
    # Swift call. A substitution's own count (argNum) counts as used even when a branch omits %arg (documented:
    # "the last cell makes"); any other argument a branch leaves out is an error for that branch (APP-7 review fixes:
    # a union over the branches hid a placeholder missing from `one` but present in `other`, and vice versa).
    base = {}
    for p, k in specs.items():
        if isinstance(p, str):
            sub = subs.get(p[1:], {})
            if isinstance(sub.get("argNum"), int):
                base[sub["argNum"]] = "lld"
            continue
        base[p] = k
    branches = []
    for name in sorted(names):
        cats = subs.get(name, {}).get("variations", {}).get("plural", {})
        options = []
        for cat in sorted(cats):
            text = cats[cat].get("stringUnit", {}).get("value", "")
            sp = parse_specs(strip_arg(text), where, Problems()) or {}
            options.append(("sub.%s.%s" % (name, cat), {p: k for p, k in sp.items() if not isinstance(p, str)}))
        if options:
            branches.append(options)
    combos = [([], {})]
    for options in branches:
        combos = [(labels + [label], {**found, **sp}) for labels, found in combos for label, sp in options]
    for labels, found in combos:
        resolved = dict(base)
        for p, k in found.items():
            resolved.setdefault(p, k)
        if resolved != expected:
            w = where + (" " + " ".join(labels) if labels else "")
            problems.error("%s: placeholders %s, Swift call passes %s" % (w, fmt_specs(resolved), fmt_specs(expected)))


def compare_specs(where, value, expected, problems, may_omit=False):
    specs = parse_specs(value, where, problems)
    if specs is None:
        return
    for p, k in specs.items():
        if isinstance(p, str) or expected.get(p) != k:
            problems.error("%s: argument %s %s does not match the Swift call %s" % (where, p, k, fmt_specs(expected)))
    if not may_omit and set(specs) != set(expected):
        problems.error("%s: placeholders %s, Swift call passes %s" % (where, fmt_specs(specs), fmt_specs(expected)))


def fmt_specs(specs):
    return "{" + ", ".join("%d:%s" % (p, specs[p]) for p in sorted(specs)) + "}" if specs else "{}"


# ---------------------------------------------------------------------------------------------- catalog I/O

def load_catalog(path, problems):
    if not os.path.exists(path):
        return None
    try:
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
    except ValueError as exc:
        problems.error("%s: invalid JSON: %s" % (os.path.relpath(path, ROOT), exc))
        return None
    rel = os.path.relpath(path, ROOT)
    if data.get("sourceLanguage") != SOURCE_LANG:
        problems.error("%s: sourceLanguage must be %s" % (rel, SOURCE_LANG))
    if data.get("version") != "1.0":
        problems.error("%s: version must be \"1.0\"" % rel)
    if not isinstance(data.get("strings"), dict):
        problems.error("%s: no strings object" % rel)
        return None
    extra = set(data) - {"sourceLanguage", "strings", "version"}
    if extra:
        problems.error("%s: unknown top-level fields %s" % (rel, sorted(extra)))
    return data


def save_catalog(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    text = json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True, separators=(",", " : "))
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(text + "\n")


def read_languages():
    langs = []
    with open(LANGS_FILE, encoding="utf-8") as fh:
        for ln in fh:
            ln = ln.split("#", 1)[0].strip()
            langs.extend(ln.split())
    return langs


def empty_catalog():
    return {"sourceLanguage": SOURCE_LANG, "strings": {}, "version": "1.0"}


# ---------------------------------------------------------------------------------------------- commands

def collect_keys(calls, problems):
    """key -> first Call; conflicting duplicates are errors."""
    keys = {}
    for c in calls:
        if not re.match(r"^[a-z0-9]+(\.[a-zA-Z0-9]+)+$", c.key):
            problems.error("%s: key %r is not lowercase dotted" % (c.loc(), c.key))
        prev = keys.get(c.key)
        if prev is None:
            keys[c.key] = c
            continue
        if prev.source != c.source or prev.kinds != c.kinds:
            problems.error("%s: key %s used with another source or other arguments than at %s"
                           % (c.loc(), c.key, prev.loc()))
    return keys


def comment_for(call):
    args = ", ".join("%d=%s" % (i + 1, "Int" if k == "lld" else "String") for i, k in enumerate(call.kinds))
    text = "%s · %s" % (os.path.relpath(call.path, ROOT), call.where or "?")
    if args:
        text += " · args " + args
    return text


def cmd_check(argv):
    argv = list(argv)
    release_langs = take_langs(argv)
    release = "--release" in argv
    if release:
        argv.remove("--release")
    no_more_arguments(argv)
    if release_langs is not None:
        if not release:
            usage_error("check --lang needs --release")
        require_listed(release_langs)

    def must_be_reviewed(lang):
        return release and (release_langs is None or lang in release_langs)

    problems = Problems()
    langs = read_languages()
    if SOURCE_LANG not in langs:
        problems.error("l10n-languages.txt must list %s" % SOURCE_LANG)
    for lang in langs:
        if lang not in PLURAL_RULES:
            problems.error("%s: no plural rule; add it to PLURAL_RULES in scripts/l10n.py (and its script to "
                           "wrong_script)" % lang)
    calls, spans = scan_swift(problems)
    catalog = load_catalog(CATALOG, problems)
    if catalog is None and not os.path.exists(CATALOG):
        if calls:
            problems.error("L10n.string calls but no %s" % os.path.relpath(CATALOG, ROOT))
        else:
            print("l10n: no catalog and no L10n.string calls yet: nothing to check")
            return report(problems)
    keys = collect_keys(calls, problems)
    if catalog is not None:
        strings = catalog["strings"]
        for key, call in sorted(keys.items()):
            entry = strings.get(key)
            if entry is None:
                problems.error("%s: key %s missing in the catalog (run scripts/l10n.py sync)" % (call.loc(), key))
                continue
            locs = entry.get("localizations", {})
            src = locs.get(SOURCE_LANG, {}).get("stringUnit", {}).get("value")
            if src != call.source:
                problems.error("%s: zh-Hans value of %s differs from the Swift source (run sync)" % (call.loc(), key))
            if entry.get("extractionState") != "manual":
                problems.error("%s: extractionState must be manual" % key)
            for lang in langs:
                if lang not in locs:
                    problems.error("%s [%s]: missing" % (key, lang))
            for lang, loc in sorted(locs.items()):
                check_localization(key, lang, loc, call.kinds, problems, must_be_reviewed(lang))
        for key in sorted(set(strings) - set(keys)):
            problems.error("catalog key %s is not used by any L10n.string call (run sync)" % key)
    check_infoplist(langs, problems, must_be_reviewed)
    lint_literals(spans, problems)
    print("l10n: %d calls, %d keys, languages %s" % (len(calls), len(keys), " ".join(langs)))
    if release:
        print("l10n: release check of %s" % " ".join(release_langs or langs))
    counted = langs + sorted(set(problems.warnings_by_lang) - set(langs))
    print("l10n: warnings by language: "
          + ", ".join("%s %d" % (lang, problems.warnings_by_lang.get(lang, 0)) for lang in counted))
    return report(problems)


def check_infoplist(langs, problems, must_be_reviewed):
    data = load_catalog(INFOPLIST, problems)
    if data is None:
        if os.path.exists(CATALOG):
            problems.error("%s missing" % os.path.relpath(INFOPLIST, ROOT))
        return
    for key in set(data["strings"]) - set(INFOPLIST_KEYS):
        problems.error("InfoPlist.xcstrings: unexpected key %s" % key)
    for key in INFOPLIST_KEYS:
        entry = data["strings"].get(key)
        if entry is None:
            problems.error("InfoPlist.xcstrings: %s missing" % key)
            continue
        locs = entry.get("localizations", {})
        for lang in langs:
            if lang not in locs:
                problems.error("InfoPlist %s [%s]: missing" % (key, lang))
        for lang, loc in sorted(locs.items()):
            check_localization("InfoPlist " + key, lang, loc, [], problems, must_be_reviewed(lang))


def report(problems):
    for w in problems.warnings[:20]:
        print("warning: " + w)
    if len(problems.warnings) > 20:
        print("warning: … %d more warnings" % (len(problems.warnings) - 20))
    for e in problems.errors:
        print("error: " + e)
    print("l10n check: %d errors, %d warnings" % (len(problems.errors), len(problems.warnings)))
    return 1 if problems.errors else 0


def cmd_sync(argv):
    problems = Problems()
    calls, _ = scan_swift(problems)
    keys = collect_keys(calls, problems)
    if problems.errors:
        return report(problems)
    catalog = load_catalog(CATALOG, problems) or empty_catalog()
    if problems.errors:
        return report(problems)
    langs = read_languages()
    strings = catalog["strings"]
    added, changed, removed = [], [], []
    for key, call in sorted(keys.items()):
        entry = strings.setdefault(key, {})
        if not entry:
            added.append(key)
        entry["extractionState"] = "manual"
        entry["comment"] = comment_for(call)
        locs = entry.setdefault("localizations", {})
        old = locs.get(SOURCE_LANG, {}).get("stringUnit", {}).get("value")
        locs[SOURCE_LANG] = {"stringUnit": {"state": "translated", "value": call.source}}
        if old is not None and old != call.source:
            changed.append(key)
            for lang, loc in locs.items():
                if lang == SOURCE_LANG:
                    continue
                for _, unit in unit_values(loc):
                    if unit.get("state") == "translated":
                        unit["state"] = "needs_review"
        for lang in langs:
            if lang not in locs:
                locs[lang] = {"stringUnit": {"state": "new", "value": ""}}
    for key in sorted(set(strings) - set(keys)):
        removed.append(key)
        del strings[key]
    save_catalog(CATALOG, catalog)
    info = load_catalog(INFOPLIST, problems)
    if info is not None:
        save_catalog(INFOPLIST, info)
    print("l10n sync: %d keys, %d added, %d source changed, %d removed" % (len(keys), len(added), len(changed),
                                                                         len(removed)))
    for k in changed:
        print("  changed: " + k)
    for k in removed:
        print("  removed: " + k)
    return 0


def display(loc):
    """Text of a table cell; `parse_cell` reads it back."""
    if loc is None:
        return ""
    if "stringUnit" in loc and not loc.get("substitutions"):
        return loc["stringUnit"].get("value", "")
    parts = []
    if "stringUnit" in loc:
        parts.append(loc["stringUnit"].get("value", ""))
    for cat, v in sorted(loc.get("variations", {}).get("plural", {}).items(), key=lambda x: PLURAL_CATEGORIES.index(x[0])):
        parts.append("[%s] %s" % (cat, v.get("stringUnit", {}).get("value", "")))
    for name, sub in sorted(loc.get("substitutions", {}).items()):
        for cat, v in sorted(sub.get("variations", {}).get("plural", {}).items(),
                             key=lambda x: PLURAL_CATEGORIES.index(x[0])):
            parts.append("[%s %s] %s" % (name, cat, v.get("stringUnit", {}).get("value", "")))
    return "\n".join(parts)


def states(loc):
    return {u.get("state") for _, u in unit_values(loc)} if loc else set()


def table_rows(langs):
    """One row per key: key, one cell per language of `langs`, note."""
    others = [lang for lang in langs if lang != SOURCE_LANG]
    problems = Problems()
    rows = []
    for path, prefix in ((INFOPLIST, "InfoPlist:"), (CATALOG, "")):
        data = load_catalog(path, problems)
        if data is None:
            continue
        for key in sorted(data["strings"]):
            entry = data["strings"][key]
            locs = entry.get("localizations", {})
            note = []
            pending = [l for l in others if "needs_review" in states(locs.get(l))]
            if pending:
                note.append("pending KT review " + "/".join(pending))
            missing = [l for l in others if not display(locs.get(l))]
            if missing:
                note.append("missing " + "/".join(missing))
            if entry.get("comment"):
                note.append(entry["comment"])
            rows.append([prefix + key] + [display(locs.get(l)) for l in langs] + ["; ".join(note)])
    return rows


def cmd_table(argv):
    argv = list(argv)
    csv_path = take_option(argv, "--csv")
    md_path = take_option(argv, "--md")
    chosen = take_langs(argv)
    no_more_arguments(argv)
    # The source column always comes first; dict.fromkeys drops repeats.
    langs = list(dict.fromkeys([SOURCE_LANG] + (read_languages() if chosen is None else chosen)))
    rows = table_rows(langs)
    header = ["key"] + langs + ["note"]
    if csv_path:
        with open(csv_path, "w", encoding="utf-8", newline="") as fh:
            w = csv.writer(fh)
            w.writerow(header)
            w.writerows(rows)
    md = ["# Translations (generated by scripts/l10n.py table — do not edit by hand)", "",
          "%d keys. zh-Hans is the source; a text in another language is pending KT review until its state is "
          "`translated`." % len(rows), ""]
    group = None
    for r in rows:
        g = r[0].split(".")[0]
        if g != group:
            group = g
            md += ["", "## " + g, "", "| " + " | ".join(header) + " |", "|" + "---|" * len(header)]
        md.append("| " + " | ".join(c.replace("|", "\\|").replace("\n", "<br>") for c in r) + " |")
    if md_path:
        with open(md_path, "w", encoding="utf-8") as fh:
            fh.write("\n".join(md) + "\n")
    if not csv_path and not md_path:
        w = csv.writer(sys.stdout)
        w.writerow(header)
        w.writerows(rows)
    else:
        print("l10n table: %d rows" % len(rows))
    return 0


def set_value(data, key, lang, value, state):
    entry = data["strings"].get(key)
    if entry is None:
        raise KeyError(key)
    entry.setdefault("localizations", {})[lang] = {"stringUnit": {"state": state, "value": value}}


def parse_cell(text):
    """Reads a table cell (see `display`): (text before the plural lines or None, {name: {category: text}}), where the
    name "" stands for `variations`. ValueError when the plural lines are malformed."""
    base = None
    plurals = {}
    last = None
    for line in text.split("\n"):
        m = PLURAL_LINE_RE.fullmatch(line)
        if m:
            last = (m.group(1) or "", m.group(2))
            if last[1] in plurals.setdefault(last[0], {}):
                raise ValueError("two %s lines" % line[:line.index("]") + 1])
            plurals[last[0]][last[1]] = m.group(3)
        elif line.startswith("["):
            raise ValueError("cannot read plural line %r (want `[one] …`, or `[name one] …` for a substitution)"
                             % line)
        elif last:
            plurals[last[0]][last[1]] += "\n" + line
        else:
            base = line if base is None else base + "\n" + line
    if any(value == "" for forms in plurals.values() for value in forms.values()):
        raise ValueError("a plural line without text")
    if "" in plurals and (base is not None or len(plurals) > 1):
        raise ValueError("[one] / [other] lines stand alone; next to other text use a substitution, `%#@name@` with "
                         "[name one] / [name other]")
    if plurals and "" not in plurals and base is None:
        raise ValueError("no text before the substitution lines")
    return base, plurals


def cell_localization(text, state, entry, lang):
    """Catalog localization for a table cell. ValueError when it cannot be read."""
    base, plurals = parse_cell(text)

    def unit(value):
        return {"stringUnit": {"state": state, "value": value}}

    def variations(forms):
        return {"plural": {cat: unit(value) for cat, value in forms.items()}}

    if not plurals:
        return unit(base)
    if "" in plurals:
        return {"variations": variations(plurals[""])}
    loc = unit(base)
    args = substitution_args(base, plurals, entry, lang)
    loc["substitutions"] = {name: {"argNum": args[name], "formatSpecifier": "lld", "variations": variations(forms)}
                            for name, forms in plurals.items()}
    return loc


def substitution_args(base, plurals, entry, lang):
    """{substitution name: argNum}, which a table cell does not show. A name this language or another language of the
    key already uses keeps its argument. One new name gets the only Int argument of the source text that is left."""
    locs = entry.get("localizations", {})
    args = {}
    for name in plurals:
        for code in [lang] + sorted(locs):
            known = locs.get(code, {}).get("substitutions", {}).get(name, {}).get("argNum")
            if known is not None:
                args[name] = known
                break
    new = [name for name in plurals if name not in args]
    if new:
        def ints(value):
            specs = parse_specs(strip_arg(value), "", Problems()) or {}
            return {pos for pos, kind in specs.items() if kind == "lld"}

        source = locs.get(SOURCE_LANG, {}).get("stringUnit", {}).get("value", "")
        left = ints(source) - ints(base) - set(args.values())
        for forms in plurals.values():
            for value in forms.values():
                left -= ints(value)
        if len(new) > 1 or len(left) != 1:
            raise ValueError("cannot tell which argument %s counts; use the substitution names of another language"
                             % ", ".join(new))
        args[new[0]] = left.pop()
    return args


def cmd_import(argv):
    argv = list(argv)
    state = take_option(argv, "--state")
    if state is not None and state not in STATES:
        usage_error("--state must be one of %s" % ", ".join(STATES))
    if not argv:
        usage_error("import needs a file")
    path = argv.pop(0)
    no_more_arguments(argv)
    problems = Problems()
    data = load_catalog(CATALOG, problems)
    info = load_catalog(INFOPLIST, problems)
    if data is None or problems.errors:
        return report(problems)
    count = unchanged = 0
    with open(path, encoding="utf-8-sig", newline="") as fh:
        reader = csv.DictReader(fh, delimiter="\t" if path.endswith(".tsv") else ",")
        columns = reader.fieldnames or []
        check_columns(columns, problems)
        if problems.errors:
            return report(problems)
        for row in reader:
            key = row["key"] or ""
            if None in row:
                problems.error("%s: more cells than columns" % key)
                continue
            target, name = data, key
            if key.startswith("InfoPlist:"):
                target, name = info or empty_catalog(), key[len("InfoPlist:"):]
            entry = target["strings"].get(name)
            if entry is None:
                problems.error("unknown key %s" % key)
                continue
            locs = entry.setdefault("localizations", {})
            for lang in columns:
                text = (row[lang] or "").replace("\r\n", "\n")
                if lang in ("key", "note", SOURCE_LANG) or text == "":
                    continue
                old = locs.get(lang)
                if state is None and text == display(old) and states(old) <= {"translated", "needs_review"}:
                    unchanged += 1
                    continue
                try:
                    locs[lang] = cell_localization(text, state or "needs_review", entry, lang)
                    count += 1
                except ValueError as exc:
                    problems.error("%s [%s]: %s" % (key, lang, exc))
    if problems.errors:
        print("l10n import: nothing written")
        return report(problems)
    save_catalog(CATALOG, data)
    if info is not None:
        save_catalog(INFOPLIST, info)
    print("l10n import: %d values set (state %s), %d unchanged" % (count, state or "needs_review", unchanged))
    return report(problems)


def check_columns(columns, problems):
    langs = read_languages()
    if "key" not in columns:
        problems.error("no `key` column")
    for name in sorted({c for c in columns if columns.count(c) > 1}):
        problems.error("column %r appears twice" % name)
    for name in columns:
        if name not in ["key", "note"] + langs:
            problems.error("unknown column %r (known: key, note, %s; for a new language run add-language first)"
                           % (name, ", ".join(langs)))


def cmd_approve(argv):
    argv = list(argv)
    langs = take_langs(argv)
    no_more_arguments(argv)
    if langs is None:
        usage_error("approve needs --lang (it never approves every language at once)")
    require_listed(langs)
    problems = Problems()
    catalogs = [(path, load_catalog(path, problems)) for path in (CATALOG, INFOPLIST)]
    for path, data in catalogs:
        if data is None and not problems.errors:
            problems.error("%s missing" % os.path.relpath(path, ROOT))
    if problems.errors:
        return report(problems)
    approved = dict.fromkeys(langs, 0)
    untranslated = dict.fromkeys(langs, 0)
    for path, data in catalogs:
        for entry in data["strings"].values():
            for lang in approved:
                for _, unit in unit_values(entry.get("localizations", {}).get(lang, {})):
                    if unit.get("state") == "needs_review":
                        unit["state"] = "translated"
                        approved[lang] += 1
                    elif unit.get("state") != "translated":
                        untranslated[lang] += 1
        save_catalog(path, data)
    for lang in approved:
        left = ", %d still untranslated (left as they are)" % untranslated[lang] if untranslated[lang] else ""
        print("l10n approve: %s: %d texts approved%s" % (lang, approved[lang], left))
    return 0


def cmd_set(argv):
    key = argv[0]
    lang = argv[argv.index("--lang") + 1]
    state = argv[argv.index("--state") + 1] if "--state" in argv else "needs_review"
    rest = [a for i, a in enumerate(argv[1:], 1) if a not in ("--lang", "--state")
            and argv[i - 1] not in ("--lang", "--state")]
    problems = Problems()
    path = INFOPLIST if key.startswith("InfoPlist:") else CATALOG
    data = load_catalog(path, problems)
    if data is None:
        return report(problems)
    set_value(data, key.replace("InfoPlist:", ""), lang, rest[0], state)
    save_catalog(path, data)
    return 0


def cmd_add_language(argv):
    code = argv[0]
    langs = read_languages()
    if code not in langs:
        with open(LANGS_FILE, "a", encoding="utf-8") as fh:
            fh.write(code + "\n")
    problems = Problems()
    for path in (CATALOG, INFOPLIST):
        data = load_catalog(path, problems)
        if data is None:
            continue
        for entry in data["strings"].values():
            entry.setdefault("localizations", {}).setdefault(code, {"stringUnit": {"state": "new", "value": ""}})
        save_catalog(path, data)
    print("l10n: added %s" % code)
    return report(problems)


COMMANDS = {"check": cmd_check, "sync": cmd_sync, "table": cmd_table, "import": cmd_import,
            "approve": cmd_approve, "set": cmd_set, "add-language": cmd_add_language}

if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1] not in COMMANDS:
        print(__doc__)
        sys.exit(2)
    sys.exit(COMMANDS[sys.argv[1]](sys.argv[2:]))
