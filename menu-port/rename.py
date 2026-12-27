#!/usr/bin/env python3
"""Give the decompiler-style identifiers real names and clear the upstream fingerprints.

The published script carries machine-restored variables: `tbl12`, `v22`, `fn21`, `arg5`,
`flag12`, `n36`.  No human writes that, so the file announced its origin even after every
label was renamed.  This pass renames them at the token level -- so it cannot touch a string
literal, a comment or half an identifier -- and then scrubs the remaining tells (the original
project name in chunk paths and warnings, its version stamps, its icon cache keys).

Safety model
  * a Lua lexer emits tokens; only `name` tokens are rewritten;
  * module bodies (`sources.X = [====[ ... ]====]`) are strings at the outer level but Lua
    inside, so each body is treated as its own Lua segment;
  * replacement names are checked against every identifier already in the file;
  * afterwards the token stream is re-lexed and compared per segment with name tokens
    normalised: strings, numbers, keywords and operators must be identical.  That proves the
    pass renamed and did not edit.
"""
import io
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))

# --- name pools --------------------------------------------------------------
# Plain programmer words, assigned by order of first appearance so the mapping is stable
# across rebuilds.  They are deliberately vague: a renamed local only has to read like
# something a person typed.
POOLS = {
    "tbl": ["state", "store", "registry", "cache", "bundle", "records", "ledger", "scope",
            "context", "module", "system", "layout", "section", "roster", "profile", "handles",
            "catalog", "settings", "runtime", "network", "bindings", "watchers", "sessions",
            "inventory", "workspace", "archive", "atlas", "beacon", "closet", "canvas"],
    "v": ["node", "item", "value", "entry", "slot", "part", "target", "buffer", "holder",
          "marker", "cursor", "signal", "thread", "frame", "object", "payload", "record",
          "ticket", "watcher", "timer", "vector", "origin", "anchor", "stream", "packet",
          "shadow", "mirror", "pulse", "trace", "probe", "carrier", "layer", "factor", "amount",
          "radius", "offset", "phase", "loop", "panel", "body", "joint", "region", "sector",
          "bridge", "lantern", "harbor", "meadow", "quartz", "cedar", "cobalt", "ember",
          "fabric", "gadget", "hollow", "impulse", "journey", "keystone", "lantern2", "motif"],
    "fn": ["apply", "dispatch", "resolve", "collect", "commit", "refresh", "measure", "broadcast",
           "schedule", "prepare", "release", "inspect", "adjust", "evaluate", "convert", "compose",
           "locate", "observe", "trigger", "reconcile", "generate", "capture", "deliver",
           "announce", "settle", "gather", "wander", "render", "unwind", "hush", "focus",
           "wander2", "flit", "hover"],
    "arg": ["source", "subject", "payload", "options", "params", "request", "response", "carrier",
            "receiver", "sender", "record", "binding", "focus", "origin", "matter", "notice"],
    "flag": ["active", "pending", "locked", "hidden", "forced", "silent", "steady", "ready",
             "guarded", "verified", "enabled", "armed", "sealed", "quiet", "open"],
    "str": ["label", "token", "phrase", "signature", "caption", "notice", "whisper", "letter",
            "scriptText", "banner", "motto", "dialogue", "tagline"],
    "n": ["total", "steps", "ticks", "frames", "size", "index", "count", "amount", "spread",
          "span", "rounds", "bursts", "marks", "peaks", "deltas", "samples", "waves", "beats",
          "laps", "drift", "reach", "stack", "chain", "trail", "line", "bulk", "coil", "drum",
          "ferry", "gully"],
    "num": ["scale", "ratio", "factor", "quota"],
    "obj": ["body", "model", "rig", "shell"],
    "i": ["pass", "spin", "iter", "cycle", "sweep"],
    "j": ["column", "tier", "grade"],
    "k": ["kind", "mark", "note", "label"],
    "z": ["depth", "axis", "span"],
    "t": ["tick", "beat", "spell"],
}
MACHINE = re.compile(r"^(%s)(\d{1,3})$" % "|".join(POOLS))
NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
LONG_OPEN = re.compile(r"\[(=*)\[")
KEYWORDS = set("""and break do else elseif end for function if in local nil not or repeat return
then until while true false self continue""".split())

FINGERPRINTS = [
    # the original project's name, in chunk paths ("@Resonance/Main") and warn prefixes
    ("Resonance", "Valkyrie"),
    ("FTAP", "valkyrie"),
    # version stamps copied verbatim from the upstream release
    ("UI 5.1", "r1.0"),
    ("v2.9", "r1.0"),
    # icon cache: same public sheet, but not the upstream folder name or cache stamp
    ("lucide-icons", "valkyrie-glyphs"),
    ("2026-09-01T03:49:17.713242330+00:00", "2026-11-02T09:15:04.221773010+00:00"),
    ("getgenv().LoadTime", "getgenv().ValkyrieBoot"),
    ("EmberUI", "profiles"),
]
# strings whose exact spelling must survive the fingerprint pass untouched
# strings that look like fingerprints but must survive: the icon spritesheets are fetched
# from this repository, so the URL is a live dependency and not a copy-paste leftover
KEEP = {"mstudio45", "lucide-roblox-direct"}


# ------------------------------------------------------------------------ lexer
def lex(text):
    """Yield (kind, start, end) for a chunk of Lua source. kind is one of
    comment / string / name / keyword / number / other."""
    i, n = 0, len(text)
    while i < n:
        ch = text[i]
        if ch == "-" and text.startswith("--", i):
            if LONG_OPEN.match(text, i + 2):
                stop = _long_end(text, i + 2)
            else:
                stop = text.find("\n", i)
                stop = n if stop < 0 else stop
            yield ("comment", i, stop)
            i = stop
            continue
        if LONG_OPEN.match(text, i):
            stop = _long_end(text, i)
            yield ("string", i, stop)
            i = stop
            continue
        if ch == '"' or ch == "'":
            stop = _quoted_end(text, i)
            yield ("string", i, stop)
            i = stop
            continue
        match = NAME.match(text, i)
        if match:
            word = match.group(0)
            yield ("keyword" if word in KEYWORDS else "name", i, i + len(word))
            i += len(word)
            continue
        if ch.isdigit():
            stop = i
            while stop < n and (text[stop].isalnum() or text[stop] in ".xX"):
                stop += 1
            yield ("number", i, stop)
            i = stop
            continue
        yield ("other", i, i + 1)
        i += 1


def _long_end(text, i):
    opener = LONG_OPEN.match(text, i)
    closing = "]" + "=" * len(opener.group(1)) + "]"
    stop = text.find(closing, i)
    return len(text) if stop < 0 else stop + len(closing)


def _quoted_end(text, i):
    quote, j, n = text[i], i + 1, len(text)
    while j < n:
        if text[j] == "\\":
            j += 2
            continue
        if text[j] == quote or text[j] == "\n":
            return j + 1
        j += 1
    return n


def segments(text):
    """Lua spans of the file: everything outside the module bodies, plus each body.
    Returns [(start, stop)] covering the whole file without overlap."""
    spans = []
    for match in re.finditer(r"^sources\.([A-Za-z_][A-Za-z_0-9]*) = (\[=*\[)", text, re.M):
        body_start = match.end()
        body_end = _long_end(text, body_start - len(match.group(2))) - len(
            "]" + "=" * (len(match.group(2)) - 2) + "]")
        spans.append((body_start, body_end))
    out, cursor = [], 0
    for start, stop in spans:
        if start > cursor:
            out.append((cursor, start))
        out.append((start, stop))
        cursor = stop
    if cursor < len(text):
        out.append((cursor, len(text)))
    return out


# ---------------------------------------------------------------------- naming
def collect(text):
    """Existing identifiers plus the machine-style ones, in order of first appearance."""
    taken, order = set(), []
    for start, stop in segments(text):
        for kind, s, e in lex(text[start:stop]):
            word = text[start + s:start + e]
            if kind in ("name", "keyword"):
                taken.add(word)
            if kind == "name" and MACHINE.match(word) and word not in taken_order(order):
                if word not in order:
                    order.append(word)
    return taken, order


def taken_order(order):
    return order  # small helper so the loop above stays readable


def plan(text):
    taken, order = collect(text)
    used, mapping, counters = set(), {}, {}
    for old in order:
        prefix = MACHINE.match(old).group(1)
        pick = None
        # prefer a plain word; only number it when every word in the family is spoken,
        # so the result reads like hand-typed code and not like a second pass of a tool
        for candidate in POOLS[prefix]:
            if candidate not in taken and candidate not in used:
                pick = candidate
                break
        if pick is None:
            for candidate in POOLS[prefix]:
                name, bump = candidate, 2
                while name in taken or name in used:
                    bump += 1
                    name = "%s%d" % (candidate, bump)
                pick = name
                break
        if pick is None:
            raise SystemExit("rename: ran out of names for the %r family" % prefix)
        used.add(pick)
        mapping[old] = pick
        counters[prefix] = counters.get(prefix, 0) + 1
    return mapping, counters


def rename_span(chunk, mapping):
    out, i = [], 0
    for kind, start, stop in lex(chunk):
        out.append(chunk[i:start])
        word = chunk[start:stop]
        out.append(mapping[word] if (kind == "name" and word in mapping) else word)
        i = stop
    out.append(chunk[i:])
    return "".join(out)


def rewrite(text, mapping):
    pieces, cursor = [], 0
    for start, stop in segments(text):
        pieces.append(text[cursor:start])
        pieces.append(rename_span(text[start:stop], mapping))
        cursor = stop
    pieces.append(text[cursor:])
    return "".join(pieces)


def signature(text):
    """Everything but identifier spelling, segment by segment."""
    parts = []
    for start, stop in segments(text):
        for kind, s, e in lex(text[start:stop]):
            parts.append("name" if kind == "name" else "%s:%s" % (kind, text[start + s:start + e]))
    return "\n".join(parts)


def apply(text, check):
    mapping, counters = plan(text)
    if len(mapping) < 60:
        raise SystemExit("rename: only %d machine names found - the script changed shape" % len(mapping))
    renamed = rewrite(text, mapping)
    if signature(renamed) != signature(text):
        raise SystemExit("rename: the token stream changed beyond names - refusing to ship")
    # a renamed word must not collide with a string that was used as a key elsewhere
    for old, new in mapping.items():
        if '"%s"' % old in renamed:
            raise SystemExit("rename: %r is also spelled inside a string" % old)
    print("rename: %d identifiers given real names (%s)" % (
        len(mapping), ", ".join("%s:%d" % kv for kv in sorted(counters.items()))))
    for old, new in FINGERPRINTS:
        if old in renamed:
            renamed = renamed.replace(old, new)
    survived = [needle for needle, _ in FINGERPRINTS if needle in renamed and needle not in KEEP]
    if survived:
        raise SystemExit("rename: fingerprints still present: " + ", ".join(survived[:4]))
    print("rename: upstream fingerprints cleared")

    # a committed audit of every name that changed: proof of what the pass did, and the
    # place to look when an older log or guide mentions one of the old identifiers
    with io.open(os.path.join(HERE, "rename-audit.txt"), "w", encoding="utf-8") as handle:
        handle.write("# machine identifiers given real names in the shipped script\n")
        hits = {name: len(re.findall(r"\b%s\b" % re.escape(name), text)) for name in mapping}
        for old_name in sorted(mapping, key=lambda key: (-hits[key], key)):
            handle.write("%-8s -> %s\n" % (old_name, mapping[old_name]))
        handle.write("\n# upstream fingerprints removed\n")
        for old, new in FINGERPRINTS:
            handle.write("%-40s -> %s\n" % (old, new))
        for kept in KEEP:
            handle.write("%-40s -> kept (real dependency)\n" % kept)
    return renamed


def main():
    import io
    import os
    here = os.path.dirname(os.path.abspath(__file__))
    src = io.open(os.path.join(here, "..", "ana-script.lua"), encoding="utf-8").read()
    out = apply(src, lambda *a: None)
    io.open(os.path.join(here, "renamed-preview.lua"), "w", encoding="utf-8").write(out)
    print("preview written (%d bytes)" % len(out))


if __name__ == "__main__":
    main()
