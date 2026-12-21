#!/usr/bin/env bash
# Turns the upstream project into the Plenipo TestFlight build, in the CI checkout only, so that the
# project in the repository stays close to upstream:
# - the app target (EudiWallet) gets the Plenipo bundle identifier, name and team, automatic signing and
#   the entitlements in plenipo/EudiWallet.plenipo.entitlements;
# - the Identity Document Services extension is no longer built or embedded (see the entitlements file);
# - the SwiftLint run script phase does nothing: runner images carry other SwiftLint versions than the one
#   upstream pins (0.48.0), whose rules then fail the archive, and lint has no part in signing or upload.
# Usage: plenipo/prepare-testflight.sh <team id or empty> [bundle id]
set -euo pipefail
TEAM="${1:-}"
BUNDLE_ID="${2:-net.plenipo.eudiwallet}"
PBX=EudiReferenceWallet.xcodeproj/project.pbxproj

python3 - "$PBX" "$TEAM" "$BUNDLE_ID" <<'PY'
import re, sys
path, team, bundle = sys.argv[1:4]
s = open(path).read()

# The extension: drop it from the app's dependencies and from the embed phase.
for entry in (
    "9F8701CF2F6BE5BC00A865A9 /* PBXTargetDependency */,",
    "9F8701D02F6BE5BC00A865A9 /* EudiReferenceWalletIDProvider.appex in Embed ExtensionKit Extensions */,",
):
    lines = [l for l in s.split("\n") if l.strip() != entry]
    if len(lines) != len(s.split("\n")) - 1:
        sys.exit(f"expected exactly one list entry {entry!r}")
    s = "\n".join(lines)

# The app target's configurations are the ones whose entitlements are EudiWallet.entitlements.
blocks = list(re.finditer(r"\t\t[0-9A-F]{24} /\* [^*]+ \*/ = \{\n\t\t\tisa = XCBuildConfiguration;.*?\n\t\t\};", s, re.S))
app = [b for b in blocks if "CODE_SIGN_ENTITLEMENTS = EudiWallet.entitlements;" in b.group(0)]
if len(app) != 4:
    sys.exit(f"expected 4 app configurations, found {len(app)}")
def patch(block: str) -> str:
    sets = {
        "CODE_SIGN_ENTITLEMENTS": "plenipo/EudiWallet.plenipo.entitlements",
        "PRODUCT_BUNDLE_IDENTIFIER": bundle,
        "INFOPLIST_KEY_CFBundleDisplayName": '"EUDI Wallet (Plenipo test)"',
        "CODE_SIGN_STYLE": "Automatic",
        "CODE_SIGN_IDENTITY": '"Apple Development"',
        '"CODE_SIGN_IDENTITY[sdk=iphoneos*]"': '"Apple Development"',
        "DEVELOPMENT_TEAM": f'"{team}"',
        '"DEVELOPMENT_TEAM[sdk=iphoneos*]"': f'"{team}"',
        "PROVISIONING_PROFILE_SPECIFIER": '""',
        '"PROVISIONING_PROFILE_SPECIFIER[sdk=iphoneos*]"': '""',
    }
    for key, value in sets.items():
        block, n = re.subn(rf"(\n\t\t\t\t){re.escape(key)} = [^\n]*;", rf"\g<1>{key} = {value};", block)
        if n != 1:
            sys.exit(f"{key}: {n} matches")
    return block
for b in reversed(app):
    s = s[: b.start()] + patch(b.group(0)) + s[b.end():]

# The SwiftLint phase: same phase, a script that only says it was skipped.
lint = re.compile(r'(F09E1EA52AC3468300779C25 /\* Swift Lint \*/ = \{.*?shellScript = )"[^\n]*?";', re.S)
s, n = lint.subn(lambda m: m.group(1) + '"echo \\"SwiftLint skipped in the Plenipo TestFlight build\\"\\n";', s)
if n != 1:
    sys.exit(f"expected the Swift Lint phase once, found {n}")
open(path, "w").write(s)
print(f"Prepared {path}: {bundle}, team {team or '(none)'}, extension removed, lint skipped")
PY
