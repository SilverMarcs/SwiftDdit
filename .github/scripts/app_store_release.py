#!/usr/bin/env python3
"""Push-to-main App Store release automation.

Run by .github/workflows/app-store-release.yml. Two subcommands:

  version   Pick the marketing version this push ships as and write it into the
            Xcode project. Keeps the project's version when no App Store version
            has used it yet; otherwise bumps the last number of the newest used
            version (1.0.10 -> 1.0.11, 1.6 -> 1.7).

  release   Start or resume an Xcode Cloud run for the release commit, wait for its builds to
            finish processing, then for each platform it built: create or reuse
            the App Store version, copy metadata and What's New from the previous
            version, attach the build and submit it for review. A version already
            waiting for or in review is pulled back and resubmitted with the new
            build.

Environment:
  ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY   App Store Connect API key
  ASC_APP_ID                                   App Store Connect app ID
  XCODE_CLOUD_WORKFLOW_ID                      Xcode Cloud workflow that archives the app
  XCODE_PROJECT                                path to the .xcodeproj
  DRY_RUN=1                                    log writes instead of sending them
"""

import argparse
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com"
DRY_RUN = os.environ.get("DRY_RUN", "") not in ("", "0", "false")
# Xcode Cloud runs and build processing finish at any second; a short poll
# shortens the idle tail after each. 20s stays far below the API rate limit.
POLL_SECONDS = 20

# Version states that can still take a new build. Everything else (released,
# approved, pending release, replaced, removed) has closed its version number.
OPEN_STATES = {
    "PREPARE_FOR_SUBMISSION",
    "DEVELOPER_REJECTED",
    "REJECTED",
    "METADATA_REJECTED",
    "INVALID_BINARY",
    "READY_FOR_REVIEW",
    "WAITING_FOR_REVIEW",
    "IN_REVIEW",
    "WAITING_FOR_EXPORT_COMPLIANCE",
}
IN_REVIEW_STATES = {"WAITING_FOR_REVIEW", "IN_REVIEW"}
METADATA_FIELDS = ("description", "keywords", "marketingUrl", "promotionalText", "supportUrl", "whatsNew")


def log(msg):
    print(msg, flush=True)


def fail(msg):
    print(f"::error::{msg}", flush=True)
    sys.exit(1)


# --------------------------------------------------------------------------- API


class ASC:
    def __init__(self):
        self.key_id = os.environ["ASC_KEY_ID"]
        self.issuer = os.environ["ASC_ISSUER_ID"]
        self.private_key = os.environ["ASC_PRIVATE_KEY"].replace("\\n", "\n")
        self._token = None
        self._token_time = 0

    def token(self):
        now = int(time.time())
        if not self._token or now - self._token_time > 600:
            self._token = jwt.encode(
                {"iss": self.issuer, "iat": now, "exp": now + 1200, "aud": "appstoreconnect-v1"},
                self.private_key,
                algorithm="ES256",
                headers={"kid": self.key_id, "typ": "JWT"},
            )
            self._token_time = now
        return self._token

    def request(self, method, path, params=None, body=None):
        url = path if path.startswith("http") else API + path
        if params:
            url += ("&" if "?" in url else "?") + urllib.parse.urlencode(params)
        if method != "GET" and DRY_RUN:
            log(f"  [dry run] {method} {path} {json.dumps(body) if body else ''}")
            return {"data": {"id": "dry-run", "attributes": {}}}
        data = json.dumps(body).encode() if body is not None else None
        for attempt in range(5):
            req = urllib.request.Request(url, data=data, method=method)
            req.add_header("Authorization", f"Bearer {self.token()}")
            req.add_header("Content-Type", "application/json")
            try:
                with urllib.request.urlopen(req, timeout=60) as resp:
                    raw = resp.read()
                    return json.loads(raw) if raw else {}
            except urllib.error.HTTPError as e:
                text = e.read().decode(errors="replace")
                retryable = e.code in (429, 500, 502, 503, 504)
                # Writes are retried only for rate limiting, where nothing was applied.
                if retryable and (method == "GET" or e.code == 429) and attempt < 4:
                    time.sleep(5 * (attempt + 1))
                    continue
                raise RuntimeError(f"{method} {path} -> HTTP {e.code}: {text}") from None
            except (urllib.error.URLError, TimeoutError) as e:
                if method == "GET" and attempt < 4:
                    time.sleep(5 * (attempt + 1))
                    continue
                raise RuntimeError(f"{method} {path} -> {e}") from None

    def get(self, path, **params):
        return self.request("GET", path, params)

    def get_all(self, path, **params):
        params.setdefault("limit", 200)
        out = self.get(path, **params)
        items = list(out.get("data", []))
        while out.get("links", {}).get("next"):
            out = self.get(out["links"]["next"])
            items += out.get("data", [])
        return items

    def post(self, path, body):
        return self.request("POST", path, body=body)

    def patch(self, path, body):
        return self.request("PATCH", path, body=body)


# ---------------------------------------------------------------------- versions


def parse_version(s):
    try:
        return tuple(int(p) for p in s.strip().split("."))
    except ValueError:
        return None


def version_key(t):
    return t + (0,) * (4 - len(t))


def bump_last(t):
    return t[:-1] + (t[-1] + 1,)


def fmt(t):
    return ".".join(str(p) for p in t)


MARKETING_RE = re.compile(r'("?MARKETING_VERSION"?\s*=\s*)("?)([0-9][0-9.]*)"?;')


def pbxproj_path():
    return os.path.join(os.environ["XCODE_PROJECT"], "project.pbxproj")


def app_versions(asc, app_id):
    return asc.get_all(
        f"/v1/apps/{app_id}/appStoreVersions",
        **{"fields[appStoreVersions]": "platform,versionString,appVersionState,createdDate,releaseType,copyright"},
    )


def cmd_version(asc, app_id):
    path = pbxproj_path()
    text = open(path).read()
    found = [parse_version(m.group(3)) for m in MARKETING_RE.finditer(text)]
    found = [v for v in found if v]
    if not found:
        fail(f"No MARKETING_VERSION in {path}")
    project = max(found, key=version_key)

    used = []
    for v in app_versions(asc, app_id):
        a = v["attributes"]
        parsed = parse_version(a["versionString"])
        if parsed and a.get("appVersionState") not in OPEN_STATES:
            used.append(parsed)
    newest_used = max(used, key=version_key) if used else None

    if newest_used is None or version_key(project) > version_key(newest_used):
        target = project
    else:
        target = bump_last(newest_used)

    log(f"Project version {fmt(project)}, newest used App Store version "
        f"{fmt(newest_used) if newest_used else 'none'} -> shipping {fmt(target)}")

    new_text = MARKETING_RE.sub(lambda m: f"{m.group(1)}{m.group(2)}{fmt(target)}{m.group(2)};", text)
    changed = new_text != text
    if changed:
        with open(path, "w") as f:
            f.write(new_text)
        log(f"Set MARKETING_VERSION to {fmt(target)} in {path}")

    out = os.environ.get("GITHUB_OUTPUT")
    if out:
        with open(out, "a") as f:
            f.write(f"version={fmt(target)}\nchanged={'true' if changed else 'false'}\n")


# ------------------------------------------------------------------ Xcode Cloud


def source_sha(attributes):
    return (attributes.get("sourceCommit") or {}).get("commitSha")


def find_run(asc, workflow_id, sha):
    runs = asc.get(f"/v1/ciWorkflows/{workflow_id}/buildRuns", sort="-number", limit=30)["data"]
    for run in runs:
        if source_sha(run["attributes"]) == sha:
            return run
    return None


def start_run(asc, workflow_id, branch):
    repo = asc.get(f"/v1/ciWorkflows/{workflow_id}/repository")["data"]
    refs = asc.get_all(f"/v1/scmRepositories/{repo['id']}/gitReferences")
    ref = next((r for r in refs if r["attributes"].get("name") == branch
                and r["attributes"].get("kind") == "BRANCH"), None)
    if not ref:
        fail(f"Xcode Cloud repository has no branch {branch}")
    body = {"data": {"type": "ciBuildRuns", "attributes": {}, "relationships": {
        "workflow": {"data": {"type": "ciWorkflows", "id": workflow_id}},
        "sourceBranchOrTag": {"data": {"type": "scmGitReferences", "id": ref["id"]}},
    }}}
    run = asc.post("/v1/ciBuildRuns", body)["data"]
    log(f"Started Xcode Cloud run {run['id']} on {branch}")
    return run


def wait_for_run(asc, workflow_id, sha, branch, retry_failed=False):
    # Reuse an exact match on reruns. GitHub Actions starts the release archive
    # once the version commit is on the remote branch.
    run = find_run(asc, workflow_id, sha)
    if run and retry_failed:
        a = run["attributes"]
        if a.get("executionProgress") == "COMPLETE" and a.get("completionStatus") != "SUCCEEDED":
            log(f"Xcode Cloud run #{a.get('number')} for {sha[:7]} ended {a.get('completionStatus')}; rebuilding.")
            run = None
    if not run:
        log(f"Starting an Xcode Cloud run for {sha[:7]} on {branch}.")
        if DRY_RUN:
            return None
        run = start_run(asc, workflow_id, branch)

    run_id = run["id"]
    log(f"Xcode Cloud run #{run['attributes'].get('number')} ({run_id})")
    deadline = time.time() + 150 * 60
    while time.time() < deadline:
        a = asc.get(f"/v1/ciBuildRuns/{run_id}")["data"]["attributes"]
        # The start API takes a branch, whose head may change before checkout.
        built_sha = source_sha(a)
        if built_sha and built_sha != sha:
            fail(f"Xcode Cloud run {run_id} is building {built_sha[:7]}, expected {sha[:7]}")
        if a.get("executionProgress") == "COMPLETE":
            if not built_sha:
                fail(f"Xcode Cloud run {run_id} did not report its source commit")
            log(f"Xcode Cloud run finished: {a.get('completionStatus')}")
            return a.get("completionStatus"), run_id
        time.sleep(POLL_SECONDS)
    fail("Timed out waiting for Xcode Cloud")


def wait_for_builds(asc, run_id):
    """Builds the run uploaded, once processed: {platform: build}."""
    refs = []
    for _ in range(20):
        refs = asc.get(f"/v1/ciBuildRuns/{run_id}/builds")["data"]
        if refs:
            break
        time.sleep(30)
    builds = {}
    errors = []
    for ref in refs:
        deadline = time.time() + 90 * 60
        while True:
            try:
                out = asc.get(f"/v1/builds/{ref['id']}", include="preReleaseVersion")
            except RuntimeError as e:
                if "HTTP 404" not in str(e) or time.time() > deadline - 80 * 60:
                    errors.append(f"Build {ref['id']} never reached App Store Connect")
                    b = None
                    break
                time.sleep(POLL_SECONDS)
                continue
            b = out["data"]
            pre = next((i for i in out.get("included", []) if i["type"] == "preReleaseVersions"), None)
            state = b["attributes"].get("processingState")
            if pre and state == "VALID":
                break
            if state in ("FAILED", "INVALID"):
                errors.append(f"Build {b['attributes'].get('version')} processing ended {state}")
                b = None
                break
            if time.time() > deadline:
                errors.append(f"Build {ref['id']} still {state} after 90 minutes")
                b = None
                break
            log(f"Build {ref['id']} is {state or 'uploading'}; waiting...")
            time.sleep(POLL_SECONDS)
        if not b:
            continue
        platform = pre["attributes"]["platform"]
        b["_platform"] = platform
        b["_version"] = pre["attributes"]["version"]
        builds[platform] = b
        log(f"{platform}: build {b['attributes']['version']} ({b['_version']}) is ready")
    return builds, errors


# ------------------------------------------------------------- App Store side


def platform_versions(asc, app_id, platform):
    versions = [v for v in app_versions(asc, app_id) if v["attributes"]["platform"] == platform]
    versions.sort(key=lambda v: v["attributes"].get("createdDate") or "", reverse=True)
    return versions


def cancel_active_submission(asc, app_id, platform, version_id):
    subs = asc.get_all(f"/v1/apps/{app_id}/reviewSubmissions",
                       **{"filter[platform]": platform, "filter[state]": "WAITING_FOR_REVIEW,IN_REVIEW"})
    for sub in subs:
        log(f"  Pulling back review submission {sub['id']} ({sub['attributes']['state']})")
        asc.patch(f"/v1/reviewSubmissions/{sub['id']}",
                  {"data": {"type": "reviewSubmissions", "id": sub["id"], "attributes": {"canceled": True}}})
    if DRY_RUN:
        return
    deadline = time.time() + 15 * 60
    while time.time() < deadline:
        state = asc.get(f"/v1/appStoreVersions/{version_id}")["data"]["attributes"]["appVersionState"]
        busy = asc.get_all(f"/v1/apps/{app_id}/reviewSubmissions", **{
            "filter[platform]": platform, "filter[state]": "WAITING_FOR_REVIEW,IN_REVIEW,CANCELING"})
        if state not in IN_REVIEW_STATES and not busy:
            log(f"  Version is now {state}")
            return
        time.sleep(20)
    raise RuntimeError("version still in review 15 minutes after cancelling its submission")


def copy_metadata(asc, version_id, previous_id):
    """Fill empty localization fields (What's New included) from the previous version."""
    if not previous_id or version_id == "dry-run":
        return
    prev = {l["attributes"]["locale"]: l["attributes"]
            for l in asc.get_all(f"/v1/appStoreVersions/{previous_id}/appStoreVersionLocalizations")}
    cur = {l["attributes"]["locale"]: l
           for l in asc.get_all(f"/v1/appStoreVersions/{version_id}/appStoreVersionLocalizations")}
    for locale, attrs in prev.items():
        wanted = {k: attrs.get(k) for k in METADATA_FIELDS if attrs.get(k)}
        if locale not in cur:
            log(f"  Adding {locale} localization")
            asc.post("/v1/appStoreVersionLocalizations", {"data": {
                "type": "appStoreVersionLocalizations",
                "attributes": dict(wanted, locale=locale),
                "relationships": {"appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}},
            }})
            continue
        loc = cur[locale]
        missing = {k: v for k, v in wanted.items() if not loc["attributes"].get(k)}
        if missing:
            log(f"  {locale}: copying {', '.join(sorted(missing))} from previous version")
            asc.patch(f"/v1/appStoreVersionLocalizations/{loc['id']}", {"data": {
                "type": "appStoreVersionLocalizations", "id": loc["id"], "attributes": missing}})


def submit(asc, app_id, platform, version_id):
    subs = asc.get_all(f"/v1/apps/{app_id}/reviewSubmissions",
                       **{"filter[platform]": platform, "filter[state]": "READY_FOR_REVIEW,UNRESOLVED_ISSUES"})
    chosen = None
    for sub in subs:
        items = asc.get_all(f"/v1/reviewSubmissions/{sub['id']}/items", include="appStoreVersion")
        version_ids = [(i["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") for i in items]
        if version_id in version_ids:
            chosen = sub
            break
        if sub["attributes"]["state"] == "READY_FOR_REVIEW" and not chosen:
            chosen = sub
    if chosen:
        log(f"  Using review submission {chosen['id']} ({chosen['attributes']['state']})")
    else:
        chosen = asc.post("/v1/reviewSubmissions", {"data": {
            "type": "reviewSubmissions", "attributes": {"platform": platform},
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]
        log(f"  Created review submission {chosen['id']}")

    items = [] if DRY_RUN and chosen["id"] == "dry-run" else \
        asc.get_all(f"/v1/reviewSubmissions/{chosen['id']}/items", include="appStoreVersion")
    has_item = any((i["relationships"].get("appStoreVersion", {}).get("data") or {}).get("id") == version_id
                   for i in items)
    if not has_item:
        asc.post("/v1/reviewSubmissionItems", {"data": {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": {"data": {"type": "reviewSubmissions", "id": chosen["id"]}},
            "appStoreVersion": {"data": {"type": "appStoreVersions", "id": version_id}}}}})
    asc.patch(f"/v1/reviewSubmissions/{chosen['id']}", {"data": {
        "type": "reviewSubmissions", "id": chosen["id"], "attributes": {"submitted": True}}})
    return chosen["id"]


def release_platform(asc, app_id, platform, build):
    version_string = build["_version"]
    build_id = build["id"]
    log(f"\n== {platform} {version_string} (build {build['attributes']['version']})")

    if build["attributes"].get("usesNonExemptEncryption") is None:
        log("  Build has no export compliance answer; declaring no non-exempt encryption")
        asc.patch(f"/v1/builds/{build_id}", {"data": {"type": "builds", "id": build_id,
                                                      "attributes": {"usesNonExemptEncryption": False}}})

    versions = platform_versions(asc, app_id, platform)
    if any(v["attributes"]["versionString"] == version_string
           and v["attributes"]["appVersionState"] not in OPEN_STATES for v in versions):
        raise RuntimeError(f"version {version_string} is already used on the App Store; "
                           "this build cannot be submitted")
    open_version = next((v for v in versions if v["attributes"]["appVersionState"] in OPEN_STATES), None)
    previous = next((v for v in versions if v["attributes"]["appVersionState"] not in OPEN_STATES), None)

    if open_version:
        vid = open_version["id"]
        a = open_version["attributes"]
        attached = (asc.get(f"/v1/appStoreVersions/{vid}/relationships/build").get("data") or {}).get("id")
        if a["appVersionState"] in IN_REVIEW_STATES:
            if attached == build_id:
                log(f"  {a['versionString']} is already {a['appVersionState']} with this build")
                return
            cancel_active_submission(asc, app_id, platform, vid)
        if a["versionString"] != version_string:
            log(f"  Renaming open version {a['versionString']} -> {version_string}")
            asc.patch(f"/v1/appStoreVersions/{vid}", {"data": {"type": "appStoreVersions", "id": vid,
                                                                "attributes": {"versionString": version_string}}})
        else:
            log(f"  Reusing version {version_string} ({a['appVersionState']})")
    else:
        attrs = {"platform": platform, "versionString": version_string}
        if previous:
            for k in ("releaseType", "copyright"):
                if previous["attributes"].get(k):
                    attrs[k] = previous["attributes"][k]
        vid = asc.post("/v1/appStoreVersions", {"data": {
            "type": "appStoreVersions", "attributes": attrs,
            "relationships": {"app": {"data": {"type": "apps", "id": app_id}}}}})["data"]["id"]
        log(f"  Created version {version_string} ({vid})")

    copy_metadata(asc, vid, previous["id"] if previous else None)

    log(f"  Attaching build {build['attributes']['version']}")
    asc.patch(f"/v1/appStoreVersions/{vid}/relationships/build", {"data": {"type": "builds", "id": build_id}})

    sub_id = submit(asc, app_id, platform, vid)
    log(f"  Submitted for review (submission {sub_id})")


def macos_build_number_hint(asc, app_id, workflow_id, run_id):
    """Explain a missing macOS build when Xcode Cloud's number is too low.

    macOS build numbers must rise across every upload, unlike iOS ones, so a
    build numbered below an earlier (say, locally uploaded) build is rejected.
    """
    actions = asc.get(f"/v1/ciWorkflows/{workflow_id}")["data"]["attributes"].get("actions") or []
    if not any(a.get("platform") == "MACOS" for a in actions):
        return None
    number = asc.get(f"/v1/ciBuildRuns/{run_id}")["data"]["attributes"].get("number") or 0
    uploaded = asc.get("/v1/builds", **{"filter[app]": app_id, "filter[preReleaseVersion.platform]": "MAC_OS",
                                        "fields[builds]": "version", "limit": 200})["data"]
    highest = max((int(b["attributes"]["version"]) for b in uploaded
                   if b["attributes"]["version"].isdigit()), default=0)
    if number > highest:
        return None
    return (f"macOS build {number} was rejected because macOS build {highest} already exists. "
            f"Set the next build number above {highest} in App Store Connect > Xcode Cloud > "
            "Settings > Build Number, then rerun this workflow")


def cmd_release(asc, app_id, sha, branch, retry_failed=False):
    workflow_id = os.environ["XCODE_CLOUD_WORKFLOW_ID"]
    result = wait_for_run(asc, workflow_id, sha, branch, retry_failed)
    if result is None:
        log("[dry run] stopping before builds")
        return
    status, run_id = result
    if status in ("CANCELED", "SKIPPED"):
        log("The Xcode Cloud run was cancelled (usually by a newer push). Nothing to release.")
        return

    builds, errors = wait_for_builds(asc, run_id)
    if status != "SUCCEEDED":
        errors.append(f"Xcode Cloud run ended {status}; releasing only the platforms that uploaded a build")
    if not builds:
        errors.append("The Xcode Cloud run uploaded no builds")
    if "MAC_OS" not in builds:
        hint = macos_build_number_hint(asc, app_id, workflow_id, run_id)
        if hint:
            errors.append(hint)

    for platform, build in sorted(builds.items()):
        try:
            release_platform(asc, app_id, platform, build)
        except Exception as e:  # keep going with the other platforms
            errors.append(f"{platform}: {e}")
            log(f"{platform} failed: {e}")

    if errors:
        fail("; ".join(errors))
    log("\nAll platforms submitted for review.")


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("version")
    rel = sub.add_parser("release")
    rel.add_argument("--sha", required=True)
    rel.add_argument("--branch", default="main")
    rel.add_argument("--retry-failed", action="store_true",
                     help="rebuild when the commit's Xcode Cloud run already failed")
    args = parser.parse_args()

    asc = ASC()
    app_id = os.environ["ASC_APP_ID"]
    if args.cmd == "version":
        cmd_version(asc, app_id)
    else:
        cmd_release(asc, app_id, args.sha, args.branch, args.retry_failed)


if __name__ == "__main__":
    main()
