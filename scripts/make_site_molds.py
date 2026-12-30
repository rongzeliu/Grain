"""Copies the app's word lists and molds into the site, so "Try it yourself" suggests what Grain would.

Run after changing GoalMolds.swift or GoalVaguenessDetector.swift:  python3 scripts/make_site_molds.py
"""
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
molds_src = (ROOT / "Grain/GoalMolds.swift").read_text()
vague_src = (ROOT / "Grain/GoalVaguenessDetector.swift").read_text()
STRING = r'"((?:[^"\\]|\\.)*)"'


def strings(text):
    return re.findall(STRING, text)


def listed(src, name):
    return strings(re.search(rf"static let {name}\b[^=]*= \[(.*?)\n?\s*\]\n", src, re.S).group(1))


def balanced(text, start, pair):
    """The text inside the bracket at `start`, skipping brackets in string literals."""
    depth, i, quoted = 0, start, False
    while True:
        if text[i] == '"':
            quoted = not quoted
        elif not quoted and text[i] == pair[0]:
            depth += 1
        elif not quoted and text[i] == pair[1]:
            depth -= 1
            if depth == 0:
                return text[start + 1:i], i
        i += 1


def field(block, name):
    match = re.search(rf"\b{name}: {STRING}", block)
    return match.group(1) if match else ""


def array(block, name):
    match = re.search(rf"\b{name}: \[", block)
    return strings(balanced(block, match.end() - 1, "[]")[0]) if match else []


molds, at = [], molds_src.index("static let all: [GoalMold]")
while (at := molds_src.find("GoalMold(\n", at)) != -1:
    block, at = balanced(molds_src, at + len("GoalMold"), "()")
    rewords, head = [], block
    if (r := block.find("rewords: [")) != -1:
        head, body = block[:r], balanced(block, r + len("rewords: "), "[]")[0]
        for m in re.finditer(r"Reword\(", body):
            one = balanced(body, m.end() - 1, "()")[0]
            rewords.append({"keywords": array(one, "keywords"), "suggestions": array(one, "suggestions")})
    molds.append({
        "id": re.search(r"id: \.(\w+)", head).group(1), "category": re.search(r"category: \.(\w+)", head).group(1),
        **{k: array(head, k) for k in ("keywords", "looseKeywords", "unitPicks")},
        **{k: field(head, k) for k in ("subjectPrompt", "subjectExample", "unitPrompt", "timed", "timedAlone", "counted", "countedAlone")},
        "rewords": rewords,
    })

movements = [{"keywords": strings(k), "action": a} for k, a in
             re.findall(rf"\(\[([^\]]*)\], {STRING}\)", molds_src[molds_src.index("static let movements"):molds_src.index("static let fillers")])]
# The ball games are one mapped list in Swift: (["tennis"], "Play tennis").
games = re.search(r"\] \+ \[([^\]]*)\]\.map \{ \(\[\$0\], \"Play", molds_src).group(1)
movements += [{"keywords": [g], "action": f"Play {g}"} for g in strings(games)]
words = {n: listed(vague_src, n) for n in ("openEndedVerbs", "quietWords", "bareGoals", "wishfulEndings", "oneWordChores", "broadPhrases", "bareActivities", "numberWords", "timeUnits", "units", "errandVerbs", "errandPhrases")}
data = {"molds": molds, "movements": movements, "fillers": listed(molds_src, "fillers"), "keptAtTheEnd": listed(molds_src, "keptAtTheEnd"), **words}
assert len(molds) >= 9 and all(data.values()) and movements, "couldn't read the Swift sources"
out = ROOT / "site/src/molds.data.ts"
out.write_text("// Made by scripts/make_site_molds.py from the app's Swift sources. Don't edit by hand.\n"
               f"export const DATA = {json.dumps(data, ensure_ascii=False, indent=1)};\n")
print(f"{len(molds)} molds -> {out.relative_to(ROOT)}")
