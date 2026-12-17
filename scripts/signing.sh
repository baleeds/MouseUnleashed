# Chooses the code-signing identity. Sourced by build.sh and scripts/release.sh.
# Order: $CODESIGN_IDENTITY, then TEAM_ID's (from signing.local.sh) Developer
# ID Application certificate, then TEAM_ID's Apple Development certificate,
# then (with no TEAM_ID) any Apple Development certificate, then ad-hoc ("-").

_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=/dev/null
[[ -f "$_root/signing.local.sh" ]] && source "$_root/signing.local.sh"
TEAM_ID="${TEAM_ID:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-mouse-unleashed}"

_identities() {
  security find-identity -v -p codesigning 2>/dev/null | awk -F'"' 'NF > 1 {print $2}'
}

# The Developer ID Application identity for TEAM_ID (any team if unset), or "".
developer_id_identity() {
  _identities | awk -v team="($TEAM_ID)" '
    /^Developer ID Application/ && (team == "()" || index($0, team)) && !found { print; found = 1 }'
}

# The certificate's team: the OU field of its subject.
_team_of() {
  security find-certificate -c "$1" -p 2>/dev/null \
    | openssl x509 -noout -subject 2>/dev/null \
    | sed -nE 's/.*OU ?= ?([A-Z0-9]+).*/\1/p'
}

# The Apple Development identity for TEAM_ID (any team if unset), or "".
# Its name carries a personal ID, not the team, so the team is read from the
# certificate itself.
apple_development_identity() {
  local id
  while IFS= read -r id; do
    if [[ -z "$TEAM_ID" || "$(_team_of "$id")" == "$TEAM_ID" ]]; then
      echo "$id"; return
    fi
  done < <(_identities | grep '^Apple Development' || true)
}

signing_identity() {
  if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then echo "$CODESIGN_IDENTITY"; return; fi
  local id
  id="$(developer_id_identity)"
  if [[ -z "$id" ]]; then
    id="$(apple_development_identity)"
  fi
  echo "${id:--}"
}
