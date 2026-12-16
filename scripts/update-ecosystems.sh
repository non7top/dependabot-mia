#!/bin/bash
# Compares the ecosystems in GitHub's Dependabot options reference with the
# ones scan-dependabot.sh knows about and reports the difference.
# New ecosystems need an indicator file chosen by a human, so nothing is patched.

set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

DOCS_URL="${DOCS_URL:-https://docs.github.com/en/code-security/reference/supply-chain-security/dependabot-options-reference}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCANNER_SCRIPT="$SCRIPT_DIR/scan-dependabot.sh"
MIN_DOC_ECOSYSTEMS=20
TEMP_DIR=$(mktemp -d)

trap 'rm -rf "$TEMP_DIR"' EXIT

emit() {
  if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    echo "$1" >> "$GITHUB_OUTPUT"
  fi
}

fail() {
  echo -e "${RED}$1${NC}" >&2
  emit "result=ERROR"
  exit 1
}

echo "=============================================="
echo "  Ecosystem Updater"
echo "=============================================="
echo ""
echo "Fetching official docs from GitHub..."

curl -fsSL --max-time 60 "$DOCS_URL" -o "$TEMP_DIR/docs.html" || fail "Failed to fetch docs from $DOCS_URL"

echo -e "${GREEN}Docs fetched successfully${NC}"
echo ""

# Rows of the "Supported package managers" table: name, YAML value, versions
{ grep -oE '<tr><td>[^<]+</td><td><code>[a-z0-9-]+</code></td><td[^>]*>' "$TEMP_DIR/docs.html" || true; } \
  | sed -E 's#.*<code>([a-z0-9-]+)</code>.*#\1#' \
  | sort -u > "$TEMP_DIR/docs-ecosystems.txt"

DOC_COUNT=$(wc -l < "$TEMP_DIR/docs-ecosystems.txt")
if [[ "$DOC_COUNT" -lt "$MIN_DOC_ECOSYSTEMS" ]]; then
  fail "Parsed only $DOC_COUNT ecosystems from the docs (expected at least $MIN_DOC_ECOSYSTEMS); the page layout probably changed"
fi
echo -e "${GREEN}Found $DOC_COUNT ecosystems in official docs${NC}"

{ grep -oP '^\s+\["\K[^"]+' "$SCANNER_SCRIPT" || true; } | sort -u > "$TEMP_DIR/scanner-ecosystems.txt"
SCANNER_COUNT=$(wc -l < "$TEMP_DIR/scanner-ecosystems.txt")
echo -e "${YELLOW}Ecosystems in scanner: $SCANNER_COUNT${NC}"

mapfile -t NEW_ECOSYSTEMS < <(comm -23 "$TEMP_DIR/docs-ecosystems.txt" "$TEMP_DIR/scanner-ecosystems.txt")

if [[ ${#NEW_ECOSYSTEMS[@]} -eq 0 ]]; then
  echo ""
  echo -e "${GREEN}Scanner is up to date! No new ecosystems found.${NC}"
  emit "result=NO_UPDATES"
  exit 0
fi

echo ""
echo -e "${YELLOW}Found ${#NEW_ECOSYSTEMS[@]} ecosystem(s) missing from the scanner:${NC}"
for eco in "${NEW_ECOSYSTEMS[@]}"; do
  echo "  - $eco"
done

emit "result=UPDATES_FOUND"
emit "new-ecosystems=$(IFS=,; echo "${NEW_ECOSYSTEMS[*]}")"
