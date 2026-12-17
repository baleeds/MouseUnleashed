# Copy to signing.local.sh (ignored by git) and fill in.
# Read by build.sh and scripts/release.sh.

# Your Apple Developer team ID (developer.apple.com/account › Membership).
# Builds sign with this team's "Developer ID Application" certificate.
TEAM_ID=""

# Keychain profile holding notarization credentials, created with
#   xcrun notarytool store-credentials <profile> --apple-id <id> --team-id <TEAM_ID>
NOTARY_PROFILE="mouse-unleashed"
