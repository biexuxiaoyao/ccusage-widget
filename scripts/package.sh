#!/bin/zsh
# package.sh — combined entry point (backward compatible):
#   build  → ./scripts/build.sh    (xcodegen + xcodebuild into build/)
#   install→ ./scripts/install.sh  (patch plists, bundle resources, sign,
#                                   copy to /Applications, lsregister, launchd)
# Legacy behaviour preserved: `./scripts/package.sh` builds, signs and
# installs exactly as before. Prefer the individual scripts for narrower
# workflows: build.sh / test.sh / install.sh / uninstall.sh / doctor.sh.
set -eu
cd "$(dirname "$0")/.."

"$(dirname "$0")/build.sh"
"$(dirname "$0")/install.sh"
