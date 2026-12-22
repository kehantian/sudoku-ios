#!/usr/bin/env python3
"""Tests of scripts/l10n.py. Python 3 standard library only; run: python3 scripts/test_l10n.py

Every test works in a temporary directory: on a small made-up project, or on copies of the real catalogs. The real
catalogs and l10n-languages.txt are only read, and the last check proves that they did not change.
"""
import contextlib
import copy
import csv
import io
import json
import os
import shutil
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True  # no scripts/__pycache__
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import l10n  # noqa: E402

REAL_FILES = (l10n.CATALOG, l10n.INFOPLIST, l10n.LANGS_FILE)
REAL_BYTES = {}

SWIFT = """
enum S {
    static var title: String { L10n.string("app.title", "数独") }
    static func steps(_ n: Int) -> String { L10n.string("a.steps", "%lld 步", .int(n)) }
    static func pair(_ h: String, _ n: Int, _ d: Int) -> String {
        L10n.string("a.pair", "%1$@另外 %2$lld 格划掉 %3$lld。", .str(h), .int(n), .int(d))
    }
}
"""


def read(path):
    with open(path, "rb") as fh:
        return fh.read()


def setUpModule():
    REAL_BYTES.update({path: read(path) for path in REAL_FILES})


def tearDownModule():
    for path, data in REAL_BYTES.items():
        assert read(path) == data, "a test changed " + path


def unit(value, state="translated"):
    return {"stringUnit": {"state": state, "value": value}}


def plural(state="translated", **forms):
    return {"variations": {"plural": {cat: unit(v, state) for cat, v in forms.items()}}}


def with_sub(value, name, arg, state="translated", **forms):
    sub = {"argNum": arg, "formatSpecifier": "lld"}
    sub.update(plural(state, **forms))
    return dict(unit(value, state), substitutions={name: sub})


# Valid texts of the made-up project: (app.title, a.steps, a.pair, photo prompt).
TEXTS = {
    "zh-Hans": (unit("数独"), unit("%lld 步"), unit("%1$@另外 %2$lld 格划掉 %3$lld。"), unit("用于保存。")),
    "en": (unit("Sudoku"), plural(one="%lld step", other="%lld steps"),
           with_sub("Remove %3$lld from %#@cells@ of %1$@.", "cells", 2, one="%arg other cell",
                    other="%arg other cells"),
           unit("Used to save.")),
    "de": (unit("Sudoku"), plural(one="%lld Schritt", other="%lld Schritte"),
           with_sub("%1$@: %3$lld aus %#@cells@ streichen.", "cells", 2, one="%arg weiteren Zelle",
                    other="%arg weiteren Zellen"),
           unit("Zum Sichern des Bildes.")),
    "fr": (unit("Sudoku"), plural(one="%lld étape", other="%lld étapes"),
           with_sub("%1$@ : retirez %3$lld de %#@cells@.", "cells", 2, one="%arg autre case",
                    other="%arg autres cases"),
           unit("Pour enregistrer l’image.")),
    "ja": (unit("ナンプレ"), unit("%lld ステップ"), unit("%1$@の他の %2$lld マスから %3$lld を消します。"),
           unit("画像の保存に使います。")),
    "ko": (unit("스도쿠"), unit("%lld단계"), unit("%1$@의 다른 %2$lld칸에서 %3$lld 제거"), unit("이미지를 저장합니다.")),
}


class ProjectTest(unittest.TestCase):
    """Points l10n at a temporary project."""

    def setUp(self):
        self.dir = tempfile.mkdtemp(prefix="l10n-test-")
        self.addCleanup(shutil.rmtree, self.dir)
        self.path = lambda *names: os.path.join(self.dir, *names)

    def redirect(self, **paths):
        for name, value in paths.items():
            self.addCleanup(setattr, l10n, name, getattr(l10n, name))
            setattr(l10n, name, value)

    def project(self, *langs):
        """The made-up project in these languages (zh-Hans is added)."""
        langs = ("zh-Hans",) + langs
        os.makedirs(self.path("App"))
        os.makedirs(self.path("Sources"))
        self.redirect(ROOT=self.dir, APP_DIR=self.path("App"), CORE_DIR=self.path("Sources"),
                      CATALOG=self.path("Localizable.xcstrings"), INFOPLIST=self.path("InfoPlist.xcstrings"),
                      LANGS_FILE=self.path("l10n-languages.txt"))
        with open(self.path("App", "S.swift"), "w", encoding="utf-8") as fh:
            fh.write(SWIFT)
        with open(l10n.LANGS_FILE, "w", encoding="utf-8") as fh:
            fh.write("# comment\n" + "".join(lang + "\n" for lang in langs))
        rows = {"app.title": 0, "a.steps": 1, "a.pair": 2, "CFBundleDisplayName": 0,
                "NSPhotoLibraryAddUsageDescription": 3}
        for path, keys in ((l10n.CATALOG, ("app.title", "a.steps", "a.pair")), (l10n.INFOPLIST, l10n.INFOPLIST_KEYS)):
            catalog = l10n.empty_catalog()
            for key in keys:
                catalog["strings"][key] = {
                    "extractionState": "manual",
                    "localizations": {lang: copy.deepcopy(TEXTS[lang][rows[key]]) for lang in langs}}
            l10n.save_catalog(path, catalog)

    def real_copies(self):
        """Copies of the real catalogs and language list, with the real Swift sources."""
        for path in REAL_FILES:
            shutil.copy(path, self.dir)
        self.redirect(**{name: self.path(os.path.basename(getattr(l10n, name)))
                         for name in ("CATALOG", "INFOPLIST", "LANGS_FILE")})

    def run_command(self, *argv):
        """(exit code, stdout + stderr) of `l10n.py argv…`."""
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            try:
                code = l10n.COMMANDS[argv[0]](list(argv[1:]))
            except SystemExit as exc:
                code = exc.code
        return code, out.getvalue()

    def assert_check(self, code, *expected, args=()):
        got, out = self.run_command("check", *args)
        self.assertEqual(got, code, out)
        for text in expected:
            self.assertIn(text, out)
        return out

    def loc(self, key, lang, path=None):
        with open(path or l10n.CATALOG, encoding="utf-8") as fh:
            return json.load(fh)["strings"][key]["localizations"].get(lang)

    def put(self, key, lang, loc, path=None):
        path = path or l10n.CATALOG
        with open(path, encoding="utf-8") as fh:
            data = json.load(fh)
        data["strings"][key]["localizations"][lang] = loc
        l10n.save_catalog(path, data)

    def snapshot(self):
        return read(l10n.CATALOG), read(l10n.INFOPLIST)

    def write_csv(self, *rows, encoding="utf-8"):
        with open(self.path("in.csv"), "w", encoding=encoding, newline="") as fh:
            csv.writer(fh).writerows(rows)
        return self.path("in.csv")


class CheckTests(ProjectTest):
    def test_valid_project(self):
        self.project("en", "de", "fr", "ja", "ko")
        out = self.assert_check(0, "0 errors, 0 warnings")
        self.assertIn("warnings by language: zh-Hans 0, en 0, de 0, fr 0, ja 0, ko 0", out)

    def test_one_and_other_required(self):
        for lang in ("en", "es", "fr", "de"):
            problems = l10n.Problems()
            l10n.check_localization("k", lang, plural(other="%lld x"), ["lld"], problems, False)
            self.assertEqual(problems.errors, ["k [%s]: plural categories ['other'] (need one and other)" % lang])
            problems = l10n.Problems()
            l10n.check_localization("k", lang, with_sub("a %#@n@", "n", 1, one="%arg x"), ["lld"], problems, False)
            self.assertEqual(problems.errors, ["k [%s] sub.n: plural categories ['one'] (need one and other)" % lang])

    def test_plain_text_is_fine_where_plurals_exist(self):
        problems = l10n.Problems()
        l10n.check_localization("k", "de", unit("Übrig: %lld"), ["lld"], problems, False)
        self.assertEqual(problems.errors, [])

    def test_no_plurals_in_japanese_and_korean(self):
        for lang in ("ja", "ko"):
            for loc in (plural(other="%lld"), with_sub("%#@n@", "n", 1, other="%arg")):
                problems = l10n.Problems()
                l10n.check_localization("k", lang, loc, ["lld"], problems, False)
                self.assertEqual(problems.errors,
                                 ["k [%s]: this language has no plural forms, use plain text" % lang])

    def test_chinese_plurals_need_only_other(self):
        for lang in ("zh-Hans", "zh-Hant"):
            problems = l10n.Problems()
            l10n.check_localization("k", lang, plural(other="%lld 格"), ["lld"], problems, False)
            self.assertEqual(problems.errors, [])

    def test_french_one_shows_the_number(self):
        cases = [(plural(one="une étape", other="%lld étapes"), 1),
                 (with_sub("a %#@n@", "n", 1, one="une étape", other="%arg étapes"), 1),
                 (with_sub("a %#@n@", "n", 1, one="la dernière case", other="les autres"), 0)]
        for loc, errors in cases:
            for lang, expected in (("fr", errors), ("de", 0)):
                problems = l10n.Problems()
                l10n.check_localization("k", lang, loc, ["lld"], problems, False)
                self.assertEqual(len(problems.errors), expected, (lang, problems.errors))

    def test_language_without_a_plural_rule(self):
        self.project("en")
        with open(l10n.LANGS_FILE, "a", encoding="utf-8") as fh:
            fh.write("it\n")
        self.assert_check(1, "it: no plural rule")

    def test_wrong_script(self):
        cases = {
            "en": (["Sudoku × “−” … ›"], ["数", "かな", "가", "ok。", "ＯＫ"]),
            "de": (["Größe: weiß"], ["Zeile 行"]),
            "es": (["¿Año, niño?"], ["fila「3」"]),
            "fr": (["Terminé : l’été"], ["ligne，"]),
            "ko": (["스도쿠 3행 (ABC)"], ["第 3행", "數"]),
            "ja": (["国会で学ぶ「数独」、剝・頰・塡・々"], ["这里", "数字换位置", "笼"]),
            "zh-Hant": (["這裡 かな 가"], []),
        }
        for lang, (good, bad) in cases.items():
            for text in good:
                self.assertIsNone(l10n.wrong_script(lang, text), (lang, text))
            for text in bad:
                self.assertIsNotNone(l10n.wrong_script(lang, text), (lang, text))

    def test_wrong_script_is_an_error_in_plural_branches_and_infoplist(self):
        self.project("en", "ja")
        self.put("a.steps", "en", plural(one="%lld 步", other="%lld steps"))
        self.put("CFBundleDisplayName", "ja", unit("杀手"), l10n.INFOPLIST)
        self.assert_check(1, "a.steps [en] plural.one: must not contain Chinese, Japanese or Korean characters: 步",
                          "InfoPlist CFBundleDisplayName [ja]: must not contain Han characters outside the Japanese "
                          "character set: 杀", "2 errors")

    def test_leftover_chinese_source_is_mostly_caught_in_japanese(self):
        """The plan's trial: 389 of 524 source texts. The share, not the count, so new keys do not break this."""
        with open(l10n.CATALOG, encoding="utf-8") as fh:
            strings = json.load(fh)["strings"]
        texts = [e["localizations"]["zh-Hans"]["stringUnit"]["value"] for e in strings.values()]
        caught = sum(1 for text in texts if l10n.wrong_script("ja", text))
        self.assertGreater(caught / len(texts), 0.65)

    def test_release_scope(self):
        self.project("en", "de", "ja")
        self.put("app.title", "en", unit("Sudoku", "needs_review"))
        self.put("a.steps", "de", plural("needs_review", one="%lld Schritt", other="%lld Schritte"))
        self.assert_check(0, "warnings by language: zh-Hans 0, en 1, de 2, ja 0")
        self.assert_check(1, "3 errors, 0 warnings", args=["--release"])
        self.assert_check(0, "release check of ja", "0 errors, 3 warnings", args=["--release", "--lang", "ja"])
        self.assert_check(1, "2 errors, 1 warnings", args=["--release", "--lang", "ja,de"])
        self.assert_check(1, "1 errors, 2 warnings", args=["--lang", "en", "--release"])

    def test_release_scope_keeps_the_other_checks(self):
        self.project("en", "ja")
        self.put("app.title", "en", unit("", "new"))
        self.assert_check(1, "app.title [en]: state new", args=["--release", "--lang", "ja"])

    def test_bad_arguments_do_not_pass(self):
        self.project("en")
        for args in (["--release", "--lang", "jp"], ["--release", "--lang"], ["--release", "--lang", ","],
                     ["--lang", "en"], ["--relase"], ["--release", "--lang", "en", "zh-Hans"]):
            self.assertEqual(self.run_command("check", *args)[0], 2, args)


class TableImportTests(ProjectTest):
    def test_real_catalog_round_trip(self):
        """table -> import changes no byte; and every cell, read back on its own, gives the catalog's structure."""
        self.real_copies()
        before = self.snapshot()
        self.assertEqual(self.run_command("table", "--csv", self.path("t.csv"))[0], 0)
        code, out = self.run_command("import", self.path("t.csv"))
        self.assertEqual(code, 0, out)
        self.assertIn("0 values set", out)
        self.assertEqual(self.snapshot(), before)
        with open(l10n.CATALOG, encoding="utf-8") as fh:
            strings = json.load(fh)["strings"]
        plurals = 0
        for key, entry in strings.items():
            for lang, loc in entry["localizations"].items():
                state = l10n.unit_values(loc)[0][1]["state"]
                self.assertEqual(l10n.cell_localization(l10n.display(loc), state, entry, lang), loc, (key, lang))
                plurals += "stringUnit" not in loc or "substitutions" in loc
        self.assertGreater(plurals, 0)

    def test_real_catalog_into_a_new_language(self):
        """The English column under a German header: a complete, valid language, plurals included."""
        self.real_copies()
        self.run_command("add-language", "de")
        self.run_command("table", "--csv", self.path("t.csv"), "--lang", "en")
        with open(self.path("t.csv"), encoding="utf-8", newline="") as fh:
            rows = list(csv.reader(fh))
        self.assertEqual(rows[0], ["key", "zh-Hans", "en", "note"])
        rows[0][2] = "de"
        code, out = self.run_command("import", self.write_csv(*rows))
        self.assertEqual(code, 0, out)
        out = self.assert_check(0)
        self.assertNotIn("de 0", out)

    def test_import_plurals(self):
        self.project("en", "de")
        path = self.write_csv(["key", "de", "note"],
                              ["a.steps", "[one] %lld Zug\n[other] %lld Züge", ""],
                              ["a.pair", "%1$@ %3$lld %#@cells@. \n[cells one] %arg Zelle\n"
                               "[cells other] %arg Zellen", ""],
                              ["InfoPlist:CFBundleDisplayName", "Sudoku!", ""])
        code, out = self.run_command("import", path)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.loc("a.steps", "de"), plural("needs_review", one="%lld Zug", other="%lld Züge"))
        self.assertEqual(self.loc("a.pair", "de"),
                         with_sub("%1$@ %3$lld %#@cells@. ", "cells", 2, "needs_review", one="%arg Zelle",
                                  other="%arg Zellen"))
        self.assertEqual(self.loc("CFBundleDisplayName", "de", l10n.INFOPLIST), unit("Sudoku!", "needs_review"))
        self.assert_check(0, "de 6")

    def test_windows_csv(self):
        """A spreadsheet's byte order mark and CRLF inside cells."""
        self.project("en", "de")
        path = self.write_csv(["key", "de"], ["a.steps", "[one] %lld Zug\r\n[other] %lld Züge"], encoding="utf-8-sig")
        code, out = self.run_command("import", path)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.loc("a.steps", "de"), plural("needs_review", one="%lld Zug", other="%lld Züge"))

    def test_new_substitution_name(self):
        """A name no language uses yet gets the one Int argument that is left, or an error."""
        self.project("en", "de")
        cell = "%%1$@ %s\n[zellen one] %%arg Zelle\n[zellen other] %%arg Zellen"
        before = self.snapshot()
        code, out = self.run_command("import", self.write_csv(["key", "de"], ["a.pair", cell % "%#@zellen@"]))
        self.assertEqual(code, 1)
        self.assertIn("a.pair [de]: cannot tell which argument zellen counts", out)
        self.assertEqual(self.snapshot(), before)
        path = self.write_csv(["key", "de"], ["a.pair", cell % "%3$lld %#@zellen@"])
        self.assertEqual(self.run_command("import", path)[0], 0)
        self.assertEqual(self.loc("a.pair", "de")["substitutions"]["zellen"]["argNum"], 2)
        self.assert_check(0)

    def test_malformed_plurals_write_nothing(self):
        self.project("en", "de")
        before = self.snapshot()
        for cell in ("[One] x\n[other] y", "[one]\n[other] y", "[one] \n[other] y", "[one] x\n[one] y\n[other] z",
                     "text\n[one] x\n[other] y", "[one] x\n[cells other] y", "[cells one] x\n[cells other] y"):
            path = self.write_csv(["key", "de"], ["app.title", "Neu"], ["a.pair", cell])
            code, out = self.run_command("import", path)
            self.assertEqual(code, 1, cell)
            self.assertIn("a.pair [de]: ", out)
            self.assertEqual(self.snapshot(), before, cell)

    def test_unknown_columns_write_nothing(self):
        self.project("en")
        before = self.snapshot()
        for header in (["key", "en", "de"], ["key", "en", "Comment"], ["key", "en", ""], ["key", "en", "en"],
                       ["Key", "en", "note"]):
            code, out = self.run_command("import", self.write_csv(header, ["app.title", "New", "x"]))
            self.assertEqual(code, 1, header)
            self.assertIn("column", out)
            self.assertEqual(self.snapshot(), before, header)
        code, out = self.run_command("import", self.write_csv(["key", "en"], ["app.title", "New", "x"]))
        self.assertEqual((code, "more cells than columns" in out), (1, True))
        code, out = self.run_command("import", self.write_csv(["key", "en"], ["no.such", "New"]))
        self.assertEqual((code, "unknown key no.such" in out), (1, True))
        self.assertEqual(self.snapshot(), before)

    def test_import_states(self):
        self.project("en", "de")
        path = self.write_csv(["key", "zh-Hans", "en", "de"], ["app.title", "ignored", "Sudoku", "Sudoku 2"])
        self.assertEqual(self.run_command("import", path)[0], 0)
        self.assertEqual(self.loc("app.title", "zh-Hans"), unit("数独"))
        self.assertEqual(self.loc("app.title", "en"), unit("Sudoku"))  # equal text keeps its state
        self.assertEqual(self.loc("app.title", "de"), unit("Sudoku 2", "needs_review"))
        self.assertEqual(self.run_command("import", path, "--state", "needs_review")[0], 0)
        self.assertEqual(self.loc("app.title", "en"), unit("Sudoku", "needs_review"))
        self.assertEqual(self.run_command("import", path, "--state", "done")[0], 2)

    def test_table_columns(self):
        self.project("en", "de", "ja")
        self.put("app.title", "ja", unit("ナンプレ", "needs_review"))
        self.run_command("table", "--csv", self.path("all.csv"), "--md", self.path("all.md"))
        with open(self.path("all.csv"), encoding="utf-8", newline="") as fh:
            rows = {row["key"]: row for row in csv.DictReader(fh)}
        self.assertEqual(list(rows["app.title"]), ["key", "zh-Hans", "en", "de", "ja", "note"])
        self.assertEqual(rows["app.title"]["note"], "pending KT review ja")
        self.assertEqual(rows["a.steps"]["de"], "[one] %lld Schritt\n[other] %lld Schritte")
        with open(self.path("all.md"), encoding="utf-8") as fh:
            self.assertIn("| key | zh-Hans | en | de | ja | note |\n|---|---|---|---|---|---|\n", fh.read())
        code, out = self.run_command("table", "--lang", "ko,de")  # ko is not in the project: an empty column
        rows = list(csv.reader(io.StringIO(out)))
        self.assertEqual((code, rows[0]), (0, ["key", "zh-Hans", "ko", "de", "note"]))
        self.assertTrue(all(row[2] == "" and "missing ko" in row[4] for row in rows[1:]))


class ApproveTests(ProjectTest):
    def test_approve_only_the_named_languages(self):
        self.project("en", "de", "ja")
        for lang in ("en", "de"):
            self.put("a.steps", lang, plural("needs_review", one="%lld a", other="%lld b"))
            self.put("CFBundleDisplayName", lang, unit("Sudoku", "needs_review"), l10n.INFOPLIST)
        self.put("app.title", "de", unit("", "new"))
        code, out = self.run_command("approve", "--lang", "de,ja")
        self.assertEqual(code, 0, out)
        self.assertIn("de: 3 texts approved, 1 still untranslated", out)
        self.assertIn("ja: 0 texts approved", out)
        self.assertEqual(self.loc("a.steps", "de"), plural(one="%lld a", other="%lld b"))
        self.assertEqual(self.loc("CFBundleDisplayName", "de", l10n.INFOPLIST), unit("Sudoku"))
        self.assertEqual(self.loc("app.title", "de"), unit("", "new"))
        self.assertEqual(self.loc("a.steps", "en"), plural("needs_review", one="%lld a", other="%lld b"))

    def test_approve_needs_known_languages(self):
        self.project("en")
        self.put("app.title", "en", unit("Sudoku", "needs_review"))
        before = self.snapshot()
        for args in ([], ["--lang"], ["--lang", "de"], ["--lang", "en,de"], ["en"]):
            self.assertEqual(self.run_command("approve", *args)[0], 2, args)
        self.assertEqual(self.snapshot(), before)

    def test_real_catalog(self):
        """Approving English on a copy clears its warnings, leaves zh-Hant alone and touches nothing but states."""
        self.real_copies()
        before = [json.loads(data) for data in self.snapshot()]
        self.assertEqual(self.run_command("approve", "--lang", "en")[0], 0)
        self.assert_check(0, "en 0", args=["--release", "--lang", "en"])
        for old, new in zip(before, map(json.loads, self.snapshot())):
            for key, entry in old["strings"].items():
                for _, text in l10n.unit_values(entry["localizations"]["en"]):
                    text["state"] = "translated"
            self.assertEqual(old, new)


if __name__ == "__main__":
    unittest.main()
