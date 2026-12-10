#!/usr/bin/env python3
"""How get-seekarr.org and the GitHub repository are doing, without a browser.

Reads four sources, read-only, and prints a report compared with the last run:

- GitHub (through `gh`): views, referrers, stars, release downloads.
- Cloudflare (GraphQL API): Web Analytics visits and AI crawler requests.
- Google Search Console (service account): queries, pages, indexing.
- Bing Webmaster Tools (API key): queries, traffic, crawl.

Credentials live in the macOS Keychain, service `cupola-site-report`:
  account `cloudflare`  API token (Account Analytics Read, Zone Analytics Read, Zone Read)
  account `google`      the service account's JSON, base64-encoded
  account `bing`        Bing Webmaster API key
A source without its credential is skipped with a note. No secret is printed or
written to disk, except the Google key in a 0600 temporary file while the JWT
is signed. Each run is saved for the next comparison in ~/.local/state/cupola-site-report
(or SITE_REPORT_HISTORY), never in the repository.

Usage: python3 scripts/site_report.py [--days 7] [--no-inspect] [--json]
"""

from __future__ import annotations

import argparse
import base64
import datetime as dt
import json
import os
import re
import ssl
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

SITE = "https://get-seekarr.org/"
HOST = "get-seekarr.org"
REPO = "matthw-labs/cupola"
KEYCHAIN = "cupola-site-report"


def history_dir() -> Path:
    """Where runs are kept: SITE_REPORT_HISTORY, or this Mac's own state folder.
    Never the repository: the numbers are ours, not the project's."""
    if os.environ.get("SITE_REPORT_HISTORY"):
        return Path(os.environ["SITE_REPORT_HISTORY"])
    return Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local" / "state")) / "cupola-site-report"


HISTORY = history_dir()
UA = "cupola-site-report/1.0"
# python.org's Python does not read the system's certificates: use macOS's own.
TLS = ssl.create_default_context(cafile="/etc/ssl/cert.pem" if Path("/etc/ssl/cert.pem").exists() else None)

# AI crawlers and search engines, told apart by user agent.
BOTS = {
    "GPTBot": "OpenAI", "OAI-SearchBot": "OpenAI", "ChatGPT-User": "OpenAI",
    "ClaudeBot": "Anthropic", "Claude-SearchBot": "Anthropic", "Claude-User": "Anthropic",
    "PerplexityBot": "Perplexity", "Perplexity-User": "Perplexity",
    "Google-Extended": "Google", "Googlebot": "Google", "GoogleOther": "Google",
    "bingbot": "Bing", "Applebot": "Apple", "meta-externalagent": "Meta",
    "Bytespider": "ByteDance", "CCBot": "Common Crawl", "Amazonbot": "Amazon",
    "DuckAssistBot": "DuckDuckGo", "YandexBot": "Yandex",
}


class Skip(Exception):
    """A source that cannot be read: it is skipped, and the report says why."""


def secret(account: str) -> str:
    r = subprocess.run(
        ["security", "find-generic-password", "-s", KEYCHAIN, "-a", account, "-w"],
        capture_output=True, text=True,
    )
    if r.returncode != 0 or not r.stdout.strip():
        raise Skip(f"no `{account}` credential in the Keychain ({KEYCHAIN})")
    return r.stdout.strip()


def http(url: str, *, data=None, headers=None, form=False):
    headers = {"User-Agent": UA, **(headers or {})}
    body = None
    if data is not None:
        if form:
            body = urllib.parse.urlencode(data).encode()
            headers["Content-Type"] = "application/x-www-form-urlencoded"
        else:
            body = json.dumps(data).encode()
            headers["Content-Type"] = "application/json"
    req = urllib.request.Request(url, data=body, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=60, context=TLS) as res:
            return json.loads(res.read() or b"null")
    except urllib.error.HTTPError as e:
        detail = e.read().decode(errors="replace")[:300]
        # The detail holds no secret: keys travel in headers or the body, and
        # only the answer is read here.
        raise Skip(f"{urllib.parse.urlsplit(url).netloc} ha risposto {e.code}: {detail}") from None


def days_back(n: int) -> list[dt.date]:
    today = dt.datetime.now(dt.timezone.utc).date()
    return [today - dt.timedelta(days=i) for i in range(n, 0, -1)]


# GitHub ---------------------------------------------------------------------

def gh(path: str):
    r = subprocess.run(["gh", "api", path], capture_output=True, text=True)
    if r.returncode != 0:
        raise Skip(f"gh api {path}: {r.stderr.strip()[:200]}")
    return json.loads(r.stdout)


def github(days: int) -> dict:
    views = gh(f"repos/{REPO}/traffic/views")
    since = (dt.datetime.now(dt.timezone.utc).date() - dt.timedelta(days=days)).isoformat()
    recent = [v for v in views["views"] if v["timestamp"][:10] > since]
    repo = gh(f"repos/{REPO}")
    downloads = {}
    for rel in gh(f"repos/{REPO}/releases?per_page=5"):
        for a in rel["assets"]:
            downloads[f"{rel['tag_name']}/{a['name']}"] = a["download_count"]
    return {
        "views": sum(v["count"] for v in recent),
        "visitors_max_day": max((v["uniques"] for v in recent), default=0),
        "by_day": {v["timestamp"][:10]: [v["count"], v["uniques"]] for v in recent},
        "referrers": {r["referrer"]: r["count"] for r in gh(f"repos/{REPO}/traffic/popular/referrers")},
        "stars": repo["stargazers_count"],
        "forks": repo["forks_count"],
        "open_issues": repo["open_issues_count"],
        "downloads": downloads,
    }


# Cloudflare -----------------------------------------------------------------

CF = "https://api.cloudflare.com/client/v4"


def cf_graphql(token: str, query: str, variables: dict):
    res = http(f"{CF}/graphql", data={"query": query, "variables": variables},
               headers={"Authorization": f"Bearer {token}"})
    if res.get("errors"):
        raise Skip("Cloudflare GraphQL: " + "; ".join(e.get("message", "?") for e in res["errors"])[:300])
    return res["data"]["viewer"]


RUM = """
query($acct: String!, $since: Time!, $until: Time!) {
  viewer { accounts(filter: {accountTag: $acct}) {
    total: rumPageloadEventsAdaptiveGroups(limit: 1, filter: {datetime_geq: $since, datetime_lt: $until, requestHost: "%s"}) {
      count sum { visits } }
    pages: rumPageloadEventsAdaptiveGroups(limit: 50, orderBy: [sum_visits_DESC], filter: {datetime_geq: $since, datetime_lt: $until, requestHost: "%s"}) {
      sum { visits } dimensions { requestPath } }
    refs: rumPageloadEventsAdaptiveGroups(limit: 50, orderBy: [sum_visits_DESC], filter: {datetime_geq: $since, datetime_lt: $until, requestHost: "%s"}) {
      sum { visits } dimensions { refererHost } }
    countries: rumPageloadEventsAdaptiveGroups(limit: 50, orderBy: [sum_visits_DESC], filter: {datetime_geq: $since, datetime_lt: $until, requestHost: "%s"}) {
      sum { visits } dimensions { countryName } }
  } }
}""" % (HOST, HOST, HOST, HOST)

CRAWL = """
query($zone: String!, $since: Time!, $until: Time!) {
  viewer { zones(filter: {zoneTag: $zone}) {
    httpRequestsAdaptiveGroups(limit: 5000, filter: {datetime_geq: $since, datetime_lt: $until}) {
      count dimensions { userAgent }
    }
  } }
}"""


def merge(into: dict, rows, dim: str):
    for r in rows:
        key = r["dimensions"][dim] or "(direct)"
        into[key] = into.get(key, 0) + r["sum"]["visits"]


def cloudflare(days: int) -> dict:
    token = secret("cloudflare")
    auth = {"Authorization": f"Bearer {token}"}
    # The account comes from the zone: /accounts would need one more permission.
    zones = http(f"{CF}/zones?name={HOST}", headers=auth)["result"]
    if not zones:
        raise Skip("the token cannot see the zone: check its Zone Read permission on get-seekarr.org")
    acct, zone = zones[0]["account"]["id"], zones[0]["id"]

    visits = pageloads = 0
    pages: dict = {}
    refs: dict = {}
    countries: dict = {}
    by_day: dict = {}
    bots: dict = {}
    crawl_note = None
    # One day per request: the free plan limits the span of each query.
    for day in days_back(days):
        since = f"{day}T00:00:00Z"
        until = f"{day + dt.timedelta(days=1)}T00:00:00Z"
        v = cf_graphql(token, RUM, {"acct": acct, "since": since, "until": until})["accounts"][0]
        day_visits = v["total"][0]["sum"]["visits"] if v["total"] else 0
        visits += day_visits
        pageloads += v["total"][0]["count"] if v["total"] else 0
        by_day[str(day)] = day_visits
        merge(pages, v["pages"], "requestPath")
        merge(refs, v["refs"], "refererHost")
        merge(countries, v["countries"], "countryName")
        if crawl_note is None:
            try:
                z = cf_graphql(token, CRAWL, {"zone": zone, "since": since, "until": until})["zones"][0]
                for r in z["httpRequestsAdaptiveGroups"]:
                    ua = r["dimensions"]["userAgent"] or ""
                    for needle, owner in BOTS.items():
                        if needle.lower() in ua.lower():
                            bots[f"{owner} · {needle}"] = bots.get(f"{owner} · {needle}", 0) + r["count"]
                            break
            except Skip as e:
                crawl_note = str(e)
    top = lambda d, n=10: dict(sorted(d.items(), key=lambda kv: -kv[1])[:n])
    return {
        "visits": visits, "pageloads": pageloads, "by_day": by_day,
        "pages": top(pages), "referrers": top(refs), "countries": top(countries, 8),
        "crawlers": top(bots, 15), "crawlers_total": sum(bots.values()), "crawl_note": crawl_note,
    }


# Google Search Console -------------------------------------------------------

def b64url(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode()


def google_token() -> str:
    try:
        sa = json.loads(base64.b64decode(secret("google")))
    except (ValueError, json.JSONDecodeError):
        raise Skip("the `google` credential is not base64-encoded JSON") from None
    now = int(time.time())
    head = b64url(json.dumps({"alg": "RS256", "typ": "JWT"}).encode())
    claims = b64url(json.dumps({
        "iss": sa["client_email"], "scope": "https://www.googleapis.com/auth/webmasters.readonly",
        "aud": "https://oauth2.googleapis.com/token", "iat": now, "exp": now + 3600,
    }).encode())
    unsigned = f"{head}.{claims}".encode()
    with tempfile.TemporaryDirectory() as tmp:
        key = Path(tmp, "k.pem")
        key.touch(mode=0o600)
        key.write_text(sa["private_key"])
        r = subprocess.run(["openssl", "dgst", "-sha256", "-sign", str(key)], input=unsigned, capture_output=True)
    if r.returncode != 0:
        raise Skip("openssl did not sign the service account's JWT")
    jwt = f"{head}.{claims}.{b64url(r.stdout)}"
    return http("https://oauth2.googleapis.com/token", form=True, data={
        "grant_type": "urn:ietf:params:oauth:grant-type:jwt-bearer", "assertion": jwt,
    })["access_token"]


def sitemap_urls() -> list[str]:
    req = urllib.request.Request(f"{SITE}sitemap-index.xml", headers={"User-Agent": UA})
    index = urllib.request.urlopen(req, timeout=30, context=TLS).read().decode()
    urls = []
    for sm in re.findall(r"<loc>([^<]+)</loc>", index):
        body = urllib.request.urlopen(urllib.request.Request(sm, headers={"User-Agent": UA}), timeout=30, context=TLS).read().decode()
        urls += re.findall(r"<loc>([^<]+)</loc>", body)
    return urls


def google(days: int, inspect: bool) -> dict:
    token = google_token()
    auth = {"Authorization": f"Bearer {token}"}
    sites = [s["siteUrl"] for s in http("https://www.googleapis.com/webmasters/v3/sites", headers=auth).get("siteEntry", [])]
    prop = next((s for s in sites if s in (f"sc-domain:{HOST}", SITE)), None)
    if not prop:
        raise Skip(f"the service account cannot see the property (it sees: {sites or 'none'}): add it as a user in Search Console")
    enc = urllib.parse.quote(prop, safe="")
    end = dt.date.today() - dt.timedelta(days=1)
    start = end - dt.timedelta(days=days - 1)

    def query(dims, limit=15):
        res = http(f"https://www.googleapis.com/webmasters/v3/sites/{enc}/searchAnalytics/query", headers=auth, data={
            "startDate": str(start), "endDate": str(end), "dimensions": dims, "rowLimit": limit,
        })
        return res.get("rows", [])

    total = query([], 1)
    t = total[0] if total else {"clicks": 0, "impressions": 0, "ctr": 0, "position": 0}
    out = {
        "range": f"{start} – {end}",
        "clicks": t["clicks"], "impressions": t["impressions"],
        "ctr": round(t["ctr"] * 100, 1), "position": round(t["position"], 1),
        "queries": [[r["keys"][0], r["clicks"], r["impressions"], round(r["position"], 1)] for r in query(["query"])],
        "pages": [[r["keys"][0].replace(SITE, "/"), r["clicks"], r["impressions"]] for r in query(["page"])],
    }
    if inspect:
        states: dict = {}
        for url in sitemap_urls():
            # The API refuses a call now and then: retry, slowly, and let a page
            # that still does not answer leave the others alone.
            res = None
            for attempt in range(3):
                try:
                    res = http("https://searchconsole.googleapis.com/v1/urlInspection/index:inspect", headers=auth,
                               data={"inspectionUrl": url, "siteUrl": prop})
                    break
                except (Skip, OSError) as e:
                    error = str(e).split(":", 1)[0] if isinstance(e, Skip) else type(e).__name__
                    if attempt < 2:
                        time.sleep(3 * (attempt + 1))
            if res is None:
                states[url.replace(SITE, "/")] = [f"inspection failed ({error})", ""]
                continue
            s = res["inspectionResult"]["indexStatusResult"]
            states[url.replace(SITE, "/")] = [s.get("coverageState", "?"), (s.get("lastCrawlTime") or "")[:10]]
        out["index"] = states
        out["indexed"] = sum(1 for v in states.values() if v[0].startswith("Submitted and indexed") or v[0] == "Indexed, not submitted in sitemap")
    return out


# Bing Webmaster -------------------------------------------------------------

def bing_date(raw: str) -> dt.date:
    ms = int(re.search(r"\d+", raw).group())
    return dt.datetime.fromtimestamp(ms / 1000, dt.timezone.utc).date()


def bing(days: int) -> dict:
    key = secret("bing")
    def call(method):
        url = f"https://ssl.bing.com/webmaster/api.svc/json/{method}?siteUrl={urllib.parse.quote(SITE, safe='')}&apikey={key}"
        try:
            return http(url)["d"] or []
        except Skip as e:
            # The URL carries the key: the error keeps only what follows it.
            raise Skip(f"Bing {method}: {str(e).split(': ', 1)[-1][:200]}") from None
    since = dt.date.today() - dt.timedelta(days=days)
    traffic = [r for r in call("GetRankAndTrafficStats") if bing_date(r["Date"]) > since]
    queries: dict = {}
    for r in call("GetQueryStats"):
        if bing_date(r["Date"]) > since:
            q = queries.setdefault(r["Query"], [0, 0])
            q[0] += r["Clicks"]; q[1] += r["Impressions"]
    crawl = sorted(call("GetCrawlStats"), key=lambda r: bing_date(r["Date"]))
    last = crawl[-1] if crawl else {}
    return {
        "clicks": sum(r["Clicks"] for r in traffic),
        "impressions": sum(r["Impressions"] for r in traffic),
        "queries": dict(sorted(queries.items(), key=lambda kv: -kv[1][1])[:15]),
        "in_index": last.get("InIndex"), "crawled_pages_last_day": last.get("CrawledPages"),
        "crawl_errors_last_day": last.get("CrawlErrors"),
        "last_crawl_day": str(bing_date(last["Date"])) if last else None,
    }


# Output ----------------------------------------------------------------------

KEYS = [("github", "views"), ("github", "stars"), ("cloudflare", "visits"), ("cloudflare", "crawlers_total"),
        ("google", "clicks"), ("google", "impressions"), ("google", "indexed"), ("bing", "clicks"),
        ("bing", "impressions"), ("bing", "in_index")]


def previous() -> dict | None:
    # Today's own earlier run is not a comparison: it is overwritten.
    today = f"{dt.date.today()}.json"
    files = sorted(f for f in HISTORY.glob("*.json") if f.name != today)
    return json.loads(files[-1].read_text()) if files else None


def show(report: dict, prev: dict | None):
    def delta(src, key):
        now = report.get(src, {}).get(key)
        before = (prev or {}).get(src, {}).get(key) if prev else None
        if now is None:
            return "—"
        if isinstance(before, (int, float)) and isinstance(now, (int, float)):
            return f"{now} ({now - before:+})"
        return str(now)

    print(f"# Report {report['date']} · last {report['days']} days"
          + (f" · compared with {prev['date']}" if prev else ""))
    for src, key in KEYS:
        print(f"  {src:<10} {key:<16} {delta(src, key)}")
    for src in ("github", "cloudflare", "google", "bing"):
        data = report.get(src)
        print(f"\n## {src}")
        if "skipped" in data:
            print(f"  skipped: {data['skipped']}")
            continue
        for k, v in data.items():
            if k in {"views", "stars", "visits", "crawlers_total", "clicks", "impressions", "indexed", "in_index"}:
                continue
            if v in (None, {}, []):
                continue
            if k == "index":
                not_indexed = {u: s for u, s in v.items() if not s[0].startswith(("Submitted and indexed", "Indexed"))}
                print(f"  not indexed ({len(not_indexed)}/{len(v)}):")
                for u, (state, crawl) in not_indexed.items():
                    print(f"    {u}  {state}  {crawl or 'never crawled'}")
                continue
            print(f"  {k}: {json.dumps(v, ensure_ascii=False)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", type=int, default=7)
    ap.add_argument("--no-inspect", action="store_true", help="skip Google's URL inspection (one call per page)")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--no-save", action="store_true")
    args = ap.parse_args()

    report = {"date": str(dt.date.today()), "days": args.days}
    sources = {
        "github": lambda: github(args.days),
        "cloudflare": lambda: cloudflare(args.days),
        "google": lambda: google(max(args.days, 28), not args.no_inspect),
        "bing": lambda: bing(max(args.days, 28)),
    }
    for name, fn in sources.items():
        try:
            report[name] = fn()
        except Skip as e:
            report[name] = {"skipped": str(e)}
        except Exception as e:  # a broken source does not stop the others
            report[name] = {"skipped": f"{type(e).__name__}: {e}"[:300]}

    prev = previous()
    if args.json:
        print(json.dumps(report, indent=2, ensure_ascii=False))
    else:
        show(report, prev)
    if not args.no_save:
        HISTORY.mkdir(parents=True, exist_ok=True)
        (HISTORY / f"{report['date']}.json").write_text(json.dumps(report, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    sys.exit(main())
