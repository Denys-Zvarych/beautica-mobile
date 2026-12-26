#!/usr/bin/env python3
"""Phase 632 QA gate: ios/Runner/PrivacyInfo.xcprivacy is well-formed and wired into the Runner target.

Runs on Ubuntu (stdlib only). Complements the macOS proofs in ios-build.yml (plutil + "manifest is inside
Runner.app"); this one fails earlier, on every PR, with a readable reason.

Usage: python3 -I scripts/ios/check_app_privacy_manifest.py [--plist FILE] [--pbxproj FILE]   (from beautica-mobile/)
Exit: 0 pass, 1 rule broken (each printed as ::error::), 2 input unreadable.
"""
import argparse
import plistlib
import re
import sys

PREFIX = "NSPrivacyCollectedDataType"
# Apple's NSPrivacyCollectedDataType* constants (Apple "Describing data use in privacy manifests").
TYPES = {PREFIX + s for s in (
    "Name EmailAddress PhoneNumber PhysicalAddress OtherUserContactInfo Health Fitness PaymentInfo CreditInfo "
    "OtherFinancialInfo SensitiveInfo Contacts EmailsOrTextMessages PhotosorVideos AudioData GameplayContent "
    "CustomerSupport OtherUserContent BrowsingHistory SearchHistory UserID DeviceID PurchaseHistory "
    "ProductInteraction AdvertisingData OtherUsageData CrashData PerformanceData OtherDiagnosticData "
    "PreciseLocation CoarseLocation OtherDataTypes EnvironmentScanning Hands Head").split()}
PURPOSES = {PREFIX + "Purpose" + s for s in (
    "ThirdPartyAdvertising DeveloperAdvertising Analytics ProductPersonalization AppFunctionality Other").split()}
ENTRY_KEYS = {PREFIX, PREFIX + "Linked", PREFIX + "Tracking", PREFIX + "Purposes"}


def check_plist(path):
    errs = []
    try:
        with open(path, "rb") as f:
            d = plistlib.load(f)
    except Exception as e:  # malformed XML / missing file
        return ["%s is not a readable plist: %s" % (path, e)], 2
    if d.get("NSPrivacyTracking") is not False:
        errs.append("NSPrivacyTracking must be the boolean false (app does not track)")
    if d.get("NSPrivacyTrackingDomains") != []:
        errs.append("NSPrivacyTrackingDomains must be an empty array")
    if not isinstance(d.get("NSPrivacyAccessedAPITypes"), list):
        errs.append("NSPrivacyAccessedAPITypes must be present as an array (empty is fine, D1-b)")
    items = d.get("NSPrivacyCollectedDataTypes")
    if not isinstance(items, list) or not items:
        return errs + ["NSPrivacyCollectedDataTypes must be a non-empty array"], 1
    seen = set()
    for i, it in enumerate(items, 1):
        t = it.get(PREFIX) if isinstance(it, dict) else None
        tag = "entry %d (%s)" % (i, t)
        if t not in TYPES:
            errs.append("%s: not an Apple NSPrivacyCollectedDataType* constant" % tag)
        if t in seen:
            errs.append("%s: duplicated type" % tag)
        seen.add(t)
        if set(it) != ENTRY_KEYS:
            errs.append("%s: keys must be exactly %s" % (tag, sorted(ENTRY_KEYS)))
        if it.get(PREFIX + "Tracking") is not False:
            errs.append("%s: Tracking must be false" % tag)
        if not isinstance(it.get(PREFIX + "Linked"), bool):
            errs.append("%s: Linked must be a boolean" % tag)
        purposes = it.get(PREFIX + "Purposes")
        if not isinstance(purposes, list) or not purposes:
            errs.append("%s: needs at least one purpose" % tag)
        else:
            for p in purposes:
                if p not in PURPOSES:
                    errs.append("%s: unknown purpose %r" % (tag, p))
    return errs, 1


def check_pbxproj(path):
    """The manifest must be in the Resources phase of the Runner native target (not just referenced)."""
    try:
        txt = open(path, encoding="utf-8").read()
    except OSError as e:
        return ["%s unreadable: %s" % (path, e)], 2
    ref = re.search(r"^\s*(\w{24}) /\* PrivacyInfo\.xcprivacy \*/ = \{isa = PBXFileReference;", txt, re.M)
    if not ref:
        return ["PrivacyInfo.xcprivacy has no PBXFileReference in project.pbxproj"], 1
    bf = re.search(r"^\s*(\w{24}) /\* PrivacyInfo\.xcprivacy in Resources \*/ = \{isa = PBXBuildFile; fileRef = %s " % ref.group(1), txt, re.M)
    if not bf:
        return ["PrivacyInfo.xcprivacy has no PBXBuildFile pointing at its file reference"], 1
    tgt = re.search(r"/\* Runner \*/ = \{\s*isa = PBXNativeTarget;.*?buildPhases = \((.*?)\);", txt, re.S)
    if not tgt:
        return ["Runner PBXNativeTarget not found"], 1
    phases = re.findall(r"(\w{24}) /\* Resources \*/", tgt.group(1))
    for ph in phases:
        blk = re.search(r"\b%s /\* Resources \*/ = \{\s*isa = PBXResourcesBuildPhase;.*?files = \((.*?)\);" % ph, txt, re.S)
        if blk and bf.group(1) in blk.group(1):
            return [], 1
    return ["PrivacyInfo.xcprivacy is not in the Runner target's Resources build phase"], 1


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--plist", default="ios/Runner/PrivacyInfo.xcprivacy")
    ap.add_argument("--pbxproj", default="ios/Runner.xcodeproj/project.pbxproj")
    a = ap.parse_args()
    errs, rc = [], 0
    for fn, p in ((check_plist, a.plist), (check_pbxproj, a.pbxproj)):
        e, r = fn(p)
        errs += e
        if r == 2:
            rc = 2
    for e in errs:
        print("::error::check_app_privacy_manifest: " + e, file=sys.stderr)
    if errs:
        return rc or 1
    print("OK check_app_privacy_manifest")
    return 0


if __name__ == "__main__":
    sys.exit(main())
