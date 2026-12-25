#!/usr/bin/env python3
"""The rules of this repository that can be checked without a Mac, in a few seconds.

    python3 scripts/check.py            all of them
    python3 scripts/check.py strings    only that one

A check that fails prints its own docstring, so that is the place to write what to do about it.
scripts/check.sh runs this and the TravelKit tests, and CI runs scripts/check.sh."""
import functools, hashlib, json, pathlib, re, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
KIT, APP = ["Packages/TravelKit/Sources"], ["App/Sources", "ShareExtension"]

def read(name):
    return (ROOT / name).read_text(encoding="utf-8")

SPECS = read("project.yml") + read("share-menu.yml")
WORKFLOWS = {p.name: read(p) for p in sorted((ROOT / ".github/workflows").glob("*.yml"))}


# ---- Reading Swift

TOKEN = re.compile(r'//[^\n]*|/\*.*?\*/|(#*)("""|")|[()]', re.S)
PLAIN = re.compile(r'[^"\\]+|.')

def blank(text):
    return re.sub(r"\S+", lambda m: " " * len(m[0]), text)

class Swift:
    """A Swift file, with everything at its own position in it.
    code: comments and texts are blank, but the code inside a text's \\( ) is there.
    texts: {start: (end, text)}, with a NUL where a value goes into the text.
    close: {position of a bracket that opens: position of the one that closes it}"""

    def __init__(self, path):
        self.name, self.src, self.parts, self.texts, self.close = path.relative_to(ROOT), path.read_text(encoding="utf-8"), [], {}, {}
        self.read_code(0)
        self.code, opened = "".join(self.parts), []
        for m in re.finditer(r"([(\[{]|(?<=\w)<)|[)\]}]|(?<!-)>", self.code):
            if m[1]:
                opened.append(m)
                continue
            while m[0] != ">" and opened and opened[-1][0] == "<":      # that was a less-than
                opened.pop()
            if opened and (m[0] == ">") == (opened[-1][0] == "<"):
                self.close[opened.pop().start()] = m.start()

    def read_code(self, i, inside=False):
        """Reads to the end of the file, or to the end of the \\( ) that i is inside of."""
        depth = 0
        while m := TOKEN.search(self.src, i):
            self.parts.append(self.src[i:m.start()])
            i = m.end()
            if m[2]:
                i = self.read_text(m)
                continue
            depth += {"(": 1, ")": -1}.get(m[0], 0)
            if inside and depth < 0:
                return i
            self.parts.append(m[0] if m[0] in "()" else blank(m[0]))
        self.parts.append(self.src[i:])

    def read_text(self, m):
        quotes, escape, out, i = m[2] + m[1], "\\" + m[1], [], m.end()
        self.parts.append(blank(m[0]))
        while not self.src.startswith(quotes, i):
            start = i
            if self.src.startswith(escape + "(", i):
                self.parts.append(blank(escape + "("))
                i = self.read_code(i + len(escape) + 1, inside=True)
                start = i - 1
                out.append("\0")
            elif self.src.startswith(escape + "u{", i):
                i = self.src.index("}", i) + 1
                out.append(chr(int(self.src[start + len(escape) + 2:i - 1], 16)))
            elif self.src.startswith(escape, i):
                i += len(escape) + 1
                out.append({"n": "\n", "t": "\t"}.get(self.src[i - 1], self.src[i - 1]))
            else:
                i = PLAIN.match(self.src, i).end()
                out.append(self.src[start:i])
            self.parts.append(blank(self.src[start:i]))
        self.parts.append(blank(quotes))
        self.texts[m.start()] = i + len(quotes), "".join(out)
        return i + len(quotes)

    def at(self, i):
        return "%s:%d" % (self.name, self.src.count("\n", 0, i) + 1)

    def body(self, i):
        """The code inside the { } that opens at i, blank inside the { } in it. It starts at i + 1."""
        out, start = [], i + 1
        while m := re.compile(r"\{").search(self.code, start, self.close[i]):
            out += self.code[start:m.end()], blank(self.code[m.end():self.close[m.start()]])
            start = self.close[m.start()]
        return "".join(out) + self.code[start:self.close[i]]

    def items(self, a, b):
        """The code from a to b, split at its commas: (label or "", start, end) for each part."""
        i = start = a
        while i <= b:
            if i == b or self.code[i] == ",":
                m = re.compile(r"\s*(?:@\w+\s+)?`?(\w+)`?(?:\s+\w+)?\s*:").match(self.code, start, i)
                yield (m[1], m.end(), i) if m else ("", start, i)
                start = i + 1
            i = self.close.get(i, i) + 1

    def arguments(self, i):
        """The items of the ( ) that opens at i."""
        return self.items(i + 1, self.close[i])

    def stored(self, m):
        """(name, code like "@Binding var Int?", has a default, position) for each stored property of the type whose { ends m. A let
        with a value isn't one of them: nothing else can set it."""
        for x in re.finditer(r"(@\w+[^\n]*? )?(?<!static )(?<!lazy )\b(var|let) ([^\n;{]*)(\{?)", self.body(m.end() - 1)):
            if x[4] and "=" not in x[3] and not re.match(r"\s*(didSet|willSet)", self.code[m.end() + x.end():]):
                continue        # computed
            found, kind = [], ""
            for label, a, b in reversed(list(self.items(m.end() + x.start(3), m.end() + x.end(3)))):
                name, (text, default, _) = label or self.code[a:b].split()[0], self.code[a:b].partition("=")
                kind = text.strip() if label else kind      # in "var a, b: Int" the type of a comes after it
                found.append((name, f"{x[1] or ''}{x[2]} {kind}", bool(default), a))
            yield from (one for one in reversed(found) if x[2] == "var" or not one[2])

@functools.lru_cache(None)
def swift(path):
    return Swift(path)

def files(folders):
    return [swift(p) for folder in folders for p in sorted((ROOT / folder).rglob("*.swift"))]


# ---- The checks. Each yields its problems, one line each.

def answers():
    """Every server call is answered twice: for real in LiveService, and made up in DemoService, which the demo, the UI tests and
    the App Store screenshots run on. The compiler asks for both, unless an extension has a default answer: then the demo quietly
    lacks the call. Remove the default and write both answers. For what the demo can't do, throw an APIError that says so."""
    def calls(kind):
        for f in files(KIT):
            for m in re.finditer(kind + r" TravelService\b[^{]*\{", f.code):
                for x in re.finditer(r"\bfunc (\w+)[^(\n]*\(|\bvar (\w+)", f.body(m.end() - 1)):
                    labels = [label + ":" for label, *_ in f.arguments(m.end() + x.end() - 1) if label] if x[1] else []
                    yield x[1] + "(" + "".join(labels) + ")" if x[1] else x[2], f.at(m.end() + x.start())
    asked = dict(calls("protocol"))
    for call, place in calls("extension"):
        if call in asked:
            yield f"{place}: an extension of TravelService answers {call} for both"


def ui_tests():
    """CI runs the UI tests class by class. Every class has one step, so none is forgotten and none runs twice. For a new class, copy
    the WalletTapTests step in .github/workflows/ios.yml, change the names in it, and add its screenshots and log to the Upload step.
    Always say what to run (-only-testing): a list of what not to run (-skip-testing) has to be remembered for every new class."""
    classes = {m[1]: (f, re.findall(r"\bfunc (test\w+)", f.code))
               for f in files(["UITests"]) for m in re.finditer(r"\bclass (\w+)\s*:\s*XCTestCase\b", f.code)}
    steps = {name: [] for name in classes}
    for workflow, text in WORKFLOWS.items():
        for step in re.split(r"\n(?= +- (?:name|uses|run):)", text)[1:]:
            place = workflow + ", " + re.match(r" +- (?:name: )?(.*)", step)[1]
            tests = set(re.findall(r"-(only|skip)-testing:TravelUITests(?:/(\w+))?(?:/(\w+))?", step))
            only = {name for kind, name, _ in tests if kind == "only" and name}
            if re.search(r"xcodebuild test\b", step) and not only:
                yield f"{place}: runs every class there is"
            for kind, name, method in sorted(tests):
                if name not in classes or (method and method not in classes[name][1]):
                    yield f"{place}: UITests has no {name}{method and '.'}{method}"
                elif kind == "skip" and not method:
                    yield f"{place}: skips {name}"
            for path in re.findall(r'(?:--output-path |--force |> )"?(artifacts/[\w.-]+|[\w-]+\.log)', step) if only else ():
                if not re.search(rf"^ +{re.escape(path)}$", text, re.M):
                    yield f"{place}: the Upload step leaves out {path}"
            for name in only & classes.keys():
                steps[name].append(place)
    for name, places in steps.items():
        if len(places) != 1:
            yield f"{classes[name][0].name}: {name} " + ("runs in " + " and in ".join(places) if places else "never runs in CI")


def bundle_ids():
    """The app's bundle IDs are in project.yml and share-menu.yml. A command for any other ID talks to an app that isn't there and
    does nothing, so use one of those."""
    prefix, ids = re.search(r"bundleIdPrefix: (\S+)", SPECS)[1], sorted(set(re.findall(r"PRODUCT_BUNDLE_IDENTIFIER: (\S+)", SPECS)))
    texts = {".github/workflows/" + name: text for name, text in WORKFLOWS.items()} | {"ci/" + p.name: read(p) for p in (ROOT / "ci").iterdir()}
    for name, text in texts.items():
        for n, line in enumerate(text.splitlines(), 1):
            for x in re.findall(re.escape(prefix) + r"\.[\w.-]*\w", line):
                if x not in ids:
                    yield f"{name}:{n}: {x} is none of {', '.join(ids)}"


LANGUAGES = ["pt-BR", "pt-PT", "es-419", "es-ES", "fr", "de", "it", "ja", "zh-Hans"]
VALUE = re.compile(r"%(?:(\d+)\$)?(lld|ld|d|@|(?:\.\d+)?l?f)")
COUNTED = re.compile(r"%(?:\d+\$)?#@\w+@")      # stands for a plural that the entry has under "substitutions"
# Texts that really are the same as in English, and where.
SAME = {
    "AI": "ja zh-Hans", "Tripola": "ja zh-Hans", "XXXX-XXXX": "ja zh-Hans", "kg": "ja zh-Hans", "km": "ja",
    "© OpenStreetMap contributors": "it ja zh-Hans", "© OpenStreetMap contributors · Apple Maps": "it ja",
    "Budget (optional)": "de", "Link (optional)": "de", "Name (optional)": "de", "Premium economy": "it",
}

def strings():
    """Every text ships in 10 languages. Its key in App/Resources/Localizable.xcstrings is the English text exactly as in Swift, with
    %@ for a text and %lld for a whole number (a % sign beside a value is %%). Add pt-BR, pt-PT, es-419, es-ES, fr, de, it, ja and
    zh-Hans, each with "state": "translated", and where the text counts something its plural forms, in English too. Keep the order
    and the format of the file, so that the diff shows only your texts.
    Write what a native speaker expects on that screen, without assuming the reader's gender or family. pt-BR and pt-PT differ, and
    so do es-419 and es-ES. Every translation has the values of the English text, as %1$@ and %2$lld where their order changes.
    A text that really is the same in a language goes in SAME in scripts/check.py. One that isn't for translation is
    Text(verbatim:) in Swift. A permission prompt is in InfoPlist.xcstrings, and in English in project.yml."""
    catalogs = {name: json.loads(read("App/Resources/" + name))["strings"] for name in ("Localizable.xcstrings", "InfoPlist.xcstrings")}
    for name, catalog in catalogs.items():
        for key, entry in catalog.items():
            if entry.get("shouldTranslate") is not False:
                yield from (f"{name}, {language}: {key!r} {problem}"
                            for language, problem in translations(key, entry.get("localizations", {})))
    known = {VALUE.sub("\0", key) for key in catalogs["Localizable.xcstrings"]}
    for place, text in shown():
        key = VALUE.sub("\0", text.replace("%", "%%") if "\0" in text else text)
        if key not in known and re.search("[A-Za-z]{2}", key):
            yield f"{place}: {text.replace(chr(0), '…')!r} is not in Localizable.xcstrings"
    for key in sorted(set(re.findall(r"NS\w+UsageDescription", SPECS)) - catalogs["InfoPlist.xcstrings"].keys()):
        yield f"project.yml: {key} is not in InfoPlist.xcstrings"

def translations(key, languages):
    def values(text):
        """{1: "@", 2: "lld"}"""
        out = {}
        for m in VALUE.finditer(COUNTED.sub("", text.replace("%%", ""))):
            out[int(m[1] or len(out) + 1)] = m[2]
        return out
    def forms(entry):
        """(plural form or "", text, its values)"""
        if "stringUnit" in entry:
            text = entry["stringUnit"]["value"]
            yield "", text, values(text) | {s["argNum"]: s["formatSpecifier"] for s in entry.get("substitutions", {}).values()}
        for form, unit in entry.get("variations", {}).get("plural", {}).items():
            yield from ((form, text, has) for _, text, has in forms(unit))
    def main(language):
        return next(((text, has) for form, text, has in forms(languages.get(language, {})) if form in ("", "other") and text), None)
    english, wants = main("en") or (key, values(key))
    for language in LANGUAGES:
        if not main(language):
            yield language, "is missing"
    for language, entry in languages.items():
        for form, text, has in forms(entry):
            # "One night" may leave the number out. No other form may.
            lost = [n for n, kind in wants.items() if n not in has and not (kind == "lld" and form in ("zero", "one", "two"))]
            stray = wants and "%" in VALUE.sub("", COUNTED.sub("", text.replace("%%", "")))
            if lost or stray or any(wants.get(n) != kind for n, kind in has.items()):
                yield language, f"has other values: {text!r}"
            # One word is often the same where the alphabet is ("Hotel"). Two hardly ever are.
            words, alike = re.findall(r"[^\W\d_][\w-]+", VALUE.sub("", text)), 0 if language in ("ja", "zh-Hans") else 1
            if language != "en" and text == english and len(words) > alike and language not in SAME.get(text, "").split():
                yield language, "is still English"


# SwiftUI translates the text these start with. The app's own views and functions are found by their LocalizedStringKey.
TRANSLATED = """Text Label Button Section Toggle Picker TextField SecureField Menu Link DatePicker Stepper ProgressView LabeledContent
    DisclosureGroup ContentUnavailableView NavigationLink LocalizedStringKey navigationTitle alert confirmationDialog Tab GroupBox help
    accessibilityLabel accessibilityHint accessibilityValue""".split()

def shown():
    """(place, text) for every text in Swift that is looked up in the catalog."""
    views = {}      # {view: labels of its texts}
    for f in files(APP):
        for m in re.finditer(r"\bstruct (\w+)[^{]*\{", f.code):
            labels = re.findall(r"\b(\w+): LocalizedStringKey\b(?!\??\s*\{)", f.body(m.end() - 1))
            views[m[1]] = views.get(m[1], set()) | set(labels)
    for f in files(APP + KIT):
        functions = {}      # {function of this file: labels or positions of its texts}
        for m in re.finditer(r"\bfunc (\w+)(?:<[^(]*>)?\(", f.code):
            for n, (label, a, b) in enumerate(f.arguments(m.end() - 1)):
                if f.code[a:b].strip().startswith("LocalizedStringKey"):
                    functions.setdefault(m[1], set()).add(n if label == "_" else label)
        for m in re.finditer(r"(?<!func )\b(?:(Fmt|LanguageBundle)\.)?(\w+)\(", f.code):
            keys = views.get(m[2], set()) | functions.get(m[2], set())
            if m[2] in TRANSLATED or m[1]:
                keys = keys | {0}
            elif m[2] == "String":
                keys = {"localized"}
            for n, (label, a, b) in enumerate(f.arguments(m.end() - 1) if keys else ()):
                if (label or n) in keys:
                    yield from whole(f, a, b)
        for m in re.finditer(r"(?::|->) LocalizedStringKey\??\s*\{", f.code):       # a property or function that answers with one
            for i, (_, text) in f.texts.items():
                if m.end() <= i < f.close[m.end() - 1] and re.search(r"([{:?]|\breturn)$", f.code[m.end() - 1:i].rstrip()):
                    yield f.at(i), text

def whole(f, a, b):
    """The texts that can be the whole value of the expression from a to b: not in brackets or added to, but both sides of a ? :"""
    i = a
    while i < b:
        if i in f.texts:
            end, text = f.texts[i]
            if re.search(r"(^|[^?]\?|:)$", f.code[a:i].strip()):
                yield f.at(i), text
            i = end
        else:
            i = f.close.get(i, i) + 1


def fields():
    """The app stays on phones for months while the server changes, so an answer can lack a field that came later, and one missing
    field loses the whole answer. Make a new field optional (Int?), or read it with decodeIfPresent(…) ?? a default in your own
    init(from:). A default on the property isn't enough: Swift's decoder ignores it. scripts/required-fields.txt lists the fields
    that every answer has always had. Add to it only for a type whose server route is as new as the type."""
    now, listed = {}, {}
    for f in files(KIT + APP):
        for name, field, i in required(f):
            now.setdefault(name, {})[field] = f.at(i)
    for line in read("scripts/required-fields.txt").splitlines():
        if not line.startswith("#"):
            name, _, names = line.partition(": ")
            listed[name] = names.split()
    for name in sorted(now.keys() | listed.keys()):
        new = {field: place for field, place in now.get(name, {}).items() if field not in listed.get(name, [])}
        if new and name not in listed:
            yield f"{min(new.values())}: {name} is a new type. If its route is new too, add this line: {name}: {' '.join(new)}"
        elif new:
            yield from (f"{place}: {name} can't be read without {field}" for field, place in new.items())
        for field in listed.get(name, []):
            if field not in now.get(name, {}):
                yield f"scripts/required-fields.txt: {name} can be read without {field} now, so take it off the list"

def required(f):
    """(type, field, position) for each value without which a type can't be decoded."""
    blocks = [(m, f.close[m.end() - 1]) for m in re.finditer(r"\b(struct|class|actor|enum|extension|func) ([\w.]+)([^{}]*)\{", f.code)]
    for m, _ in blocks:
        if m[1] == "func" or not re.search(r"\b(Decodable|Codable)\b", m[3]):
            continue
        name = ".".join(outside[2] for outside, end in blocks if outside.start() <= m.start() < end)
        body = f.body(m.end() - 1)
        if own := re.search(r"\binit\(from \w+:[^{]*\{", body):
            start = m.end() + own.end()
            for x in re.compile(r"\btry \w+\.(?:decode|nested\w+)\(").finditer(f.code, start, f.close[start - 1]):
                for label, a, b in f.arguments(x.end() - 1):
                    if label == "forKey":
                        yield name, f.code[a:b].strip(" ."), x.start()
            continue
        yield from ((name, field, i) for field, code, _, i in f.stored(m) if not code.endswith("?"))


PRIVATE = {
    "an e-mail address": r"(?<![\w.+-])[\w.+-]+@(?!\dx\b|example\.|[\w.-]+\.example\b)[\w-]+(\.[\w-]+)*\.[A-Za-z]{2,}\b",
    "an IP address": r"(?<![\w.])((25[0-5]|2[0-4]\d|1?\d?\d)(\.(?=\d)|(?![\w.]))){4}",
    "a folder of someone's computer": r"/(home|Users)/\w+",
    "the address of a private server": r"(?i)\w\.(duckdns|sslip|nip|no-ip|ddns|dynu|dyndns|ngrok(-free)?|trycloudflare|ts)\.(org|net|io|com|app|dev)\b",
    "a private key": r"-----BEGIN [A-Z ]*PRIVATE KEY",
    "a token": r"\b(gh[pousr]_|github_pat_|glpat-|sk-|[rsp]k_(live|test)_|whsec_|xox[abprs]-|AKIA|AIza|ya29\.|eyJ)[\w-]{10,}",
    "a long random text": r"(?<![\w/+=.@-])(?=[\w-]{32})([0-9a-f]{32,}|(?=[\w-]*\d)(?=[\w-]*[a-z])(?=[\w-]*[A-Z])[A-Za-z0-9_-]{32,})(?![\w/+=.-])",
}
PUBLIC = ["a@b.co", "nome@exemplo.com.br", "user@x.com", "x@privaterelay.appleid.com"]
WORDMARK = {
    "wordmark-color.svg": "79e53abd3729738bd82f55b09b5908a12d5347bb84b9cfa148350b0c9e974e91",
    "wordmark-night.svg": "53bda47f6974e0f441f9e9d030f17097f67f2a31f7c0a4a5c9008f137105a6d8",
}

def in_git(*options):
    names = subprocess.run(["git", "ls-files", "-z", *options], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\0")
    return [name for name in names if (ROOT / name).is_file()]

def private():
    """This repository is public, and what is pushed stays in its history for good. Take it out before you push. People in tests and
    in the demo are made up and have an @example.com address, the server is tripola.app, and keys and profiles are GitHub secrets.
    If it was pushed already, tell the owner: a key has to be replaced. What really may be public goes in PUBLIC in
    scripts/check.py. The value isn't printed here, because CI logs are public too."""
    for name in in_git("--cached", "--others", "--exclude-standard"):
        if re.search(r"\.(p8|p12|pfx|pem|key|cer|mobileprovision|provisionprofile|keychain|env)$|(^|/)\.env", name):
            yield f"{name}: a key, a certificate, a profile or settings"
        data = (ROOT / name).read_bytes()
        text = "" if b"\0" in data else data.decode("utf-8", "replace")
        for what, pattern in PRIVATE.items():
            for m in re.finditer(pattern, text):
                if m[0] not in [*PUBLIC, *WORDMARK.values()]:
                    yield "%s:%d: %s" % (name, text.count("\n", 0, m.start()) + 1, what)


def generated():
    """XcodeGen writes these files from project.yml, and writes over them the next time. Change project.yml instead, and take the
    file out of git with git rm --cached."""
    paths = tuple(["Travel.xcodeproj/", *re.findall(r"(?:info|entitlements):\s+path: (\S+)", SPECS)])
    yield from (f"{name}: is in git" for name in in_git() if name.startswith(paths))


def wordmark():
    """The wordmark is finished artwork. Don't redraw it or imitate it with a font: Wordmark(height:) shows it. Only when the owner
    hands over new artwork, put its SHA-256 in WORDMARK in scripts/check.py."""
    for name, sha in WORDMARK.items():
        p = ROOT / "App/Assets.xcassets/Wordmark.imageset" / name
        if not p.is_file() or hashlib.sha256(p.read_bytes()).hexdigest() != sha:
            yield f"{p.relative_to(ROOT)}: is not the finished artwork"


def words():
    """Write TravelKit.Document, not Document: the iOS 27 SDK has its own type of that name, so the short one fails in TestFlight builds
    only. Write .leading and .trailing, not .left and .right, so that a screen also works in a language read from right to left."""
    for f in files(APP):
        for m in re.finditer(r"(?<![\w.])Document\b|(?<![\w)\]?!}])\.(left|right)\b", f.code):
            yield f"{f.at(m.start())}: {m[0]}"


APPLE = []      # functions of ours that Apple has too, where a call that means Apple's looks wrong

def calls():
    """The app only compiles on a Mac, so CI needs a quarter of an hour to find a call that doesn't fit, and two branches that are fine
    on their own can break main together. Give the call the labels that its function or type has now, in their order. If it means
    Apple's function of the same name, add the name to APPLE in scripts/check.py."""
    takes, types = {}, set()        # {name: what its ( ) can hold, as regular expressions; the ~ is for a closure that comes after them}
    def add(name, parts):
        takes.setdefault(name, []).append("".join(
            ".*" if "..." in code else f"({label or '_'}:)" + ("?" if default else "~" if re.search("->|@ViewBuilder", code) else "")
            for label, code, default in parts))
    def between(f, i):
        return [(label, f.code[a:b], "=" in f.code[a:b]) for label, a, b in f.arguments(i) if f.src[a:b].strip()]
    for f in files(KIT + APP + ["UITests"]):
        for m in re.finditer(r"\bfunc (\w+)\s*(?:<[^(]*>)?\(", f.code):
            add(m[1], between(f, m.end() - 1))
        for m in re.finditer(r"\b(struct|class|actor|enum|extension) (?:\w+\.)*(\w+)[^{}]*\{", f.code):
            inits = [x for x in re.finditer(r"(?<![.\w])(\w+)[?!]?(?:<[^(]*>)?\(", f.body(m.end() - 1)) if x[1] == "init" or m[1] == "enum"]
            for x in inits:
                add(m[2] if x[1] == "init" else x[1], between(f, m.end() + x.end() - 1))
            if m[1] == "struct" and not inits:
                own = r"@(Environment|State|FocusState|AccessibilityFocusState|GestureState|Namespace)\b|.*\bvar .*\?$"
                add(m[2], [(name, code, default or re.match(own, code)) for name, code, default, _ in f.stored(m)])
            if m[1] != "extension":
                types.add(m[2])
    for f in files(APP + ["UITests"]):
        for m in re.finditer(r"(?<!func )(?<![\w@#])(\w+)\(", f.code):
            labels = [label or "_" for label, *_ in between(f, m.end() - 1)]
            closure = re.compile(r" *\{").match(f.code, f.close[m.end() - 1] + 1)
            shapes = takes.get(m[1], []) if m[1] not in APPLE else []
            # Many functions of Apple's have a name that we use too ("move"). A call means ours when they have a label in common.
            ours = m[1] in types or any(f"({label}:)" in shape for shape in shapes for label in labels if label != "_")
            if shapes and ours and not any(fits(shape, "".join(label + ":" for label in labels), closure) for shape in shapes):
                yield f"{f.at(m.start())}: no {m[1]} takes ({', '.join(labels)})"


def fits(shape, labels, closure):
    """Whether a ( ) with these labels has the shape of a function's. A closure after it is for a parameter behind those in the ( )."""
    return re.fullmatch(shape.replace("~", ""), labels) or closure and any(
        re.fullmatch(shape[:m.start()].replace("~", ""), labels) and not re.search(r"\)(?![?~])", shape[m.start():])
        for m in re.finditer(r"\([^()]*\)~", shape))


def instructions():
    """Instructions for agents stay short: every session reads them, and a check with a message reaches the person or agent who needs
    it at the right moment. When something goes wrong twice, add a check here instead of a rule in CLAUDE.md, a skill or a review guide.
    What CLAUDE.md and README.md name has to exist."""
    for name in in_git("--cached", "--others", "--exclude-standard"):
        if name not in ("CLAUDE.md", ".claude/settings.json") and re.search(
                r"(?i)(^|/)(CLAUDE|AGENTS|GEMINI|REVIEW|SKILL)(\.local)?\.md$|^\.(claude|cursor|agents)/|^\.github/copilot", name):
            yield f"{name}: more instructions for agents"
    if (size := (ROOT / "CLAUDE.md").stat().st_size) > 1200:
        yield f"CLAUDE.md: {size} bytes, and 1,200 is the limit"
    for name in ("CLAUDE.md", "README.md"):
        for path in re.findall(r"`((?:App|Packages|UITests|scripts)/[\w./-]*)`|^(scripts/[\w./-]+)", read(name), re.M):
            if not (ROOT / (path := path[0] or path[1])).exists():
                yield f"{name}: {path} doesn't exist"


def syntax():
    """The app only compiles on a Mac, so CI is its first real compile. This finds the mistakes in its Swift that show without one;
    a wrong type or name is still found in CI."""
    paths = [str(p) for folder in [*APP, "UITests"] for p in sorted((ROOT / folder).rglob("*.swift"))]
    run = subprocess.run([ROOT / "scripts-linux-swift.sh", "-frontend", "-parse", "-swift-version", "5", *paths], capture_output=True, text=True)
    if run.returncode == 127:
        print("syntax: not checked, there is no Swift here")
    elif run.returncode:
        yield from [x.replace(f"{ROOT}/", "") for x in run.stderr.splitlines() if ": error: " in x] or [run.stderr[-2000:]]


CHECKS = [answers, ui_tests, bundle_ids, strings, fields, private, generated, wordmark, words, calls, instructions, syntax]

if __name__ == "__main__":
    names = sys.argv[1:] or [check.__name__ for check in CHECKS]
    if unknown := set(names) - {check.__name__ for check in CHECKS}:
        sys.exit(f"no check is called {', '.join(unknown)}; there are {', '.join(check.__name__ for check in CHECKS)}")
    failed = []
    for check in CHECKS:
        if check.__name__ in names and (problems := list(check())):
            failed.append(check.__name__)
            print(f"{check.__name__}: {len(problems)} to fix", *problems, sep="\n  ")
            print("\n    " + check.__doc__ + "\n")
    print("scripts/check.py:", f"failed: {', '.join(failed)}" if failed else f"{', '.join(names)} passed")
    sys.exit(1 if failed else 0)
