#!/usr/bin/env python3
"""facts -- current figures for the packages a project might be built on.

Standard library only (Python 3.8+), no key, no account. Only package names and
versions are sent, never anything about the project they are meant for.

  facts.py [--since YEAR] [--json] PACKAGE...

PACKAGE is <system>:<name>[@<version>], system one of npm, cargo, pypi, go:

  facts.py npm:next npm:astro cargo:axum pypi:fastapi go:github.com/gin-gonic/gin
  facts.py npm:next@16.5.3 npm:@astrojs/node@11.2.2     # is this version affected?

Latest version, its date and licence come from deps.dev, downloads from the
registries, advisories from OSV. Without @<version> the latest one is checked.
A figure that could not be read prints as "?" with the reason below the table:
it is unknown, not zero. Exit: 0 all read, 1 something missing, 2 usage.
"""
import argparse
import concurrent.futures
import datetime
import json
import sys
import urllib.error
import urllib.parse
import urllib.request

TIMEOUT = 30
AGENT = "package-facts/1.0"     # crates.io refuses requests without one
OSV_NAMES = {"npm": "npm", "cargo": "crates.io", "pypi": "PyPI", "go": "Go"}
SEVERITIES = ["CRITICAL", "HIGH", "MODERATE", "LOW"]
SHOWN = 4                       # advisories named per package; --json has them all


class Unknown(Exception):
    """A figure that could not be read, and why."""


def fetch(url, body=None):
    data = None if body is None else json.dumps(body).encode()
    req = urllib.request.Request(url, data=data, headers={
        "User-Agent": AGENT, "Content-Type": "application/json"})
    host = urllib.parse.urlsplit(url).netloc
    try:
        with urllib.request.urlopen(req, timeout=TIMEOUT) as res:
            return json.load(res)
    except urllib.error.HTTPError as e:
        raise Unknown("%s answered %d" % (host, e.code))
    except (OSError, ValueError) as e:
        raise Unknown("%s: %s" % (host, getattr(e, "reason", None) or e))


def parse(spec):
    system, sep, name = spec.partition(":")
    if not sep or system not in OSV_NAMES or not name:
        raise argparse.ArgumentTypeError(
            "%r is not <npm|cargo|pypi|go>:<name>[@<version>]" % spec)
    # The @ of an npm scope comes first; a version's never does.
    at = name.rfind("@")
    if at > 0:
        return system, name[:at], name[at + 1:]
    return system, name, None


def release(system, name, version):
    """The version asked for (or the latest): (latest, its date, licences)."""
    base = "https://api.deps.dev/v3/systems/%s/packages/%s" % (
        system, urllib.parse.quote(name, safe=""))
    versions = fetch(base).get("versions", [])
    latest = next((v for v in versions if v.get("isDefault")), None)
    if latest is None:
        raise Unknown("deps.dev names no latest version")
    number = latest["versionKey"]["version"]
    if version and version not in [v["versionKey"]["version"] for v in versions]:
        raise Unknown("no such version: %s (latest is %s)" % (version, number))
    detail = fetch("%s/versions/%s" % (base, urllib.parse.quote(version or number, safe="")))
    return number, latest.get("publishedAt", "?")[:10], "/".join(detail.get("licenses", [])) or "?"


def downloads(system, name):
    """Downloads a week, or None where the registry publishes none."""
    quoted = urllib.parse.quote(name, safe="@/")
    if system == "npm":
        return fetch("https://api.npmjs.org/downloads/point/last-week/" + quoted)["downloads"]
    if system == "pypi":
        return fetch("https://pypistats.org/api/packages/%s/recent" % quoted.lower())["data"]["last_week"]
    if system == "cargo":                       # crates.io counts the last 90 days
        return fetch("https://crates.io/api/v1/crates/" + quoted)["crate"]["recent_downloads"] * 7 // 90
    return None


def advisories(system, name, version=None):
    """Known advisories as [{ids, published, severity}], one per problem.

    The databases overlap (GHSA, RUSTSEC, PYSEC, GO): records that name each
    other as aliases are one problem, or every count would be too high."""
    query = {"package": {"name": name, "ecosystem": OSV_NAMES[system]}}
    if version:
        query["version"] = version
    found, token = [], None
    while True:
        page = fetch("https://api.osv.dev/v1/query", dict(query, **({"page_token": token} if token else {})))
        found += [v for v in page.get("vulns", []) if not v.get("withdrawn")]
        token = page.get("next_page_token")
        if not token:
            break
    problems = []
    for v in found:
        ids = {v["id"], *(v.get("aliases") or [])}
        severity = str((v.get("database_specific") or {}).get("severity") or "").upper()
        entry = {"ids": ids, "published": v.get("published", "")[:10],
                 "severity": severity if severity in SEVERITIES else None}
        for same in [p for p in problems if p["ids"] & ids]:
            problems.remove(same)
            entry["ids"] |= same["ids"]
            entry["published"] = min(entry["published"], same["published"])
            entry["severity"] = entry["severity"] or same["severity"]
        problems.append(entry)
    return problems


def rank(severity):
    """Worst first; an unrated one may be anything, so it comes before LOW."""
    return SEVERITIES.index(severity) if severity in SEVERITIES else 2.5


def label(ids):
    """The name people search for: the CVE where there is one."""
    return min(ids, key=lambda i: (not i.startswith("CVE-"), not i.startswith("GHSA-"), i))


def gather(spec, since):
    system, name, version = spec
    row = {"package": "%s:%s" % (system, name), "checked": version, "notes": []}

    def attempt(what, call):
        try:
            return call()
        except Unknown as e:
            row["notes"].append("%s: %s" % (what, e))
        except (KeyError, TypeError) as e:
            row["notes"].append("%s: unexpected answer (%r)" % (what, e))
        return None

    found = attempt("release", lambda: release(system, name, version))
    row["latest"], row["released"], row["licence"] = found or ("?", "?", "?")
    row["checked"] = version or (found[0] if found else None)
    row["weekly"] = "n/a" if system == "go" else attempt("downloads", lambda: downloads(system, name))
    # A misspelt name has no advisories either: that must not read as "0".
    known = attempt("advisories", lambda: advisories(system, name)) if found else None
    if known is not None:
        recent = [p for p in known if p["published"] >= str(since)]
        row["advisories"] = {"total": len(recent)}
        for s in SEVERITIES[:2]:
            row["advisories"][s.lower()] = sum(p["severity"] == s for p in recent)
        row["advisories"]["unrated"] = sum(p["severity"] is None for p in recent)
        open_ = attempt("version check", lambda: advisories(system, name, row["checked"].lstrip("v")))
        row["affected_by"] = None if open_ is None else [
            {"id": label(p["ids"]), "severity": p["severity"]}
            for p in sorted(open_, key=lambda p: (rank(p["severity"]), label(p["ids"])))]
    else:
        row["advisories"] = row["affected_by"] = None
    return row


def table(rows, since):
    out = ["| package | latest | released | licence | downloads/week | advisories since %s "
           "(critical / high / all) | checked version |" % since, "|" + " --- |" * 7]
    for r in rows:
        a = r["advisories"]
        count = "?" if a is None else "%d / %d / %d" % (a["critical"], a["high"], a["total"])
        if a and a["unrated"]:
            count += " (%d unrated)" % a["unrated"]
        weekly = r["weekly"]
        weekly = "?" if weekly is None else weekly if isinstance(weekly, str) else format(weekly, ",")
        if r["affected_by"] is None:
            state = "?"
        elif r["affected_by"]:
            worst = ["%s %s" % (p["id"], (p["severity"] or "unrated").lower()) for p in r["affected_by"]]
            more = " and %d more" % (len(worst) - SHOWN) if len(worst) > SHOWN else ""
            state = "%s: AFFECTED by %d: %s%s" % (r["checked"], len(worst), ", ".join(worst[:SHOWN]), more)
        else:
            state = "%s: none known" % r["checked"]
        out.append("| " + " | ".join([r["package"], r["latest"], r["released"], r["licence"],
                                      weekly, count, state]) + " |")
    out += ["", "Read %s from deps.dev, OSV and the registries. PyPI counts mirrors and CI; "
            "cargo is the last 90 days, per week." % datetime.date.today().isoformat()]
    out += ["- %s: %s" % (r["package"], n) for r in rows for n in r["notes"]]
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("packages", nargs="+", type=parse, metavar="PACKAGE")
    ap.add_argument("--since", type=int, default=datetime.date.today().year - 1, metavar="YEAR",
                    help="count advisories from this year on (default: last year)")
    ap.add_argument("--json", action="store_true", help="print JSON instead of a table")
    args = ap.parse_args()
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        rows = list(pool.map(lambda p: gather(p, args.since), args.packages))
    print(json.dumps(rows, indent=2) if args.json else table(rows, args.since))
    return 1 if any(r["notes"] for r in rows) else 0


if __name__ == "__main__":
    sys.exit(main())
