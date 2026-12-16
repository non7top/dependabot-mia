#!/bin/bash
# Unit Tests for Dependabot Configuration Scanner

set -euo pipefail

PASS=0
FAIL=0
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCANNER="$SCRIPT_DIR/../scripts/scan-dependabot.sh"
FIXTURES="$SCRIPT_DIR/fixtures"

# Colors
GREEN='\033[0;32m'
RED='\033[0;31m'
NC='\033[0m'

assert_pass() {
  local test_name="$1"
  local fixture="$2"

  output=$("$SCANNER" "$fixture" 2>&1) || true

  if echo "$output" | grep -q "Result: PASS"; then
    echo -e "${GREEN}PASS${NC}: $test_name"
    PASS=$((PASS + 1))
  else
    echo -e "${RED}FAIL${NC}: $test_name - expected PASS"
    echo "  Output: $(echo "$output" | tail -5)"
    FAIL=$((FAIL + 1))
  fi
}

assert_fail() {
  local test_name="$1"
  local fixture="$2"
  local missing_count="$3"

  output=$("$SCANNER" "$fixture" 2>&1) || true

  if echo "$output" | grep -q "Result: FAIL"; then
    actual_missing=$(echo "$output" | grep "^Missing:" | awk '{print $NF}')
    if [[ "$actual_missing" == "$missing_count" ]]; then
      echo -e "${GREEN}PASS${NC}: $test_name"
      PASS=$((PASS + 1))
    else
      echo -e "${RED}FAIL${NC}: $test_name - expected $missing_count missing, got $actual_missing"
      FAIL=$((FAIL + 1))
    fi
  else
    echo -e "${RED}FAIL${NC}: $test_name - expected FAIL"
    FAIL=$((FAIL + 1))
  fi
}

assert_contains() {
  local test_name="$1"
  fixture="$2"
  expected="$3"

  output=$("$SCANNER" "$fixture" 2>&1) || true

  if echo "$output" | grep -q "$expected"; then
    echo -e "${GREEN}PASS${NC}: $test_name"
    PASS=$((PASS + 1))
  else
    echo -e "${RED}FAIL${NC}: $test_name - expected to find '$expected'"
    FAIL=$((FAIL + 1))
  fi
}

assert_detects_ecosystem() {
  local test_name="$1"
  fixture="$2"
  ecosystem="$3"

  output=$("$SCANNER" "$fixture" 2>&1) || true

  if echo "$output" | grep -q "$ecosystem"; then
    echo -e "${GREEN}PASS${NC}: $test_name"
    PASS=$((PASS + 1))
  else
    echo -e "${RED}FAIL${NC}: $test_name - expected to detect '$ecosystem'"
    FAIL=$((FAIL + 1))
  fi
}

echo "=============================================="
echo "  Dependabot Scanner Unit Tests"
echo "=============================================="
echo ""

# Test 1: Empty repo should pass with 0 ecosystems
echo "--- Basic Tests ---"
output=$("$SCANNER" "$FIXTURES/empty-repo" 2>&1) || true
if echo "$output" | grep -q "No supported project ecosystems detected"; then
  echo -e "${GREEN}PASS${NC}: Empty repo detected correctly"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: Empty repo not detected correctly"
  FAIL=$((FAIL + 1))
fi

# Test 2: Configured npm should pass
assert_pass "Configured npm ecosystem" "$FIXTURES/npm-configured"

# Test 3: Missing config should fail with 1 missing
assert_fail "Missing npm config" "$FIXTURES/missing-config" "1"

# Test 4: Scanner detects npm in fixture
assert_detects_ecosystem "Detects npm in npm-configured" "$FIXTURES/npm-configured" "npm"

# Test 5: Scanner detects missing npm in missing-config
assert_contains "Reports missing npm" "$FIXTURES/missing-config" "Missing"

# Test 6: Multi-ecosystem detection at root
assert_detects_ecosystem "Detects docker at root" "$FIXTURES/multi-dir" "docker"
assert_detects_ecosystem "Detects npm at root" "$FIXTURES/multi-dir" "npm"

# Test 7: Test directory (the actual test fixture)
assert_pass "Test directory passes (all configured)" "$SCRIPT_DIR/../test/"

# Test 8: Verify scanner output has PASS/FAIL
output=$("$SCANNER" "$FIXTURES/npm-configured" 2>&1) || true
if echo "$output" | grep -qE "Result: (PASS|FAIL)"; then
  echo -e "${GREEN}PASS${NC}: Output contains Result: PASS/FAIL"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: Output missing Result: PASS/FAIL"
  FAIL=$((FAIL + 1))
fi

# Test 9: Verify scanner output has ecosystem counts
output=$("$SCANNER" "$FIXTURES/multi-dir" 2>&1) || true
if echo "$output" | grep -q "Total ecosystems found:"; then
  echo -e "${GREEN}PASS${NC}: Output contains ecosystem count"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: Output missing ecosystem count"
  FAIL=$((FAIL + 1))
fi

# Test 10: Detects github-actions ecosystem
mkdir -p "$FIXTURES/gh-actions/.github/workflows"
echo "name: test" > "$FIXTURES/gh-actions/.github/workflows/test.yml"
assert_detects_ecosystem "Detects github-actions" "$FIXTURES/gh-actions" "github-actions"
rm -rf "$FIXTURES/gh-actions"

# Test 11: ecosystems filter restricts scan to the requested ecosystem
output=$("$SCANNER" "$FIXTURES/multi-dir" "docker" 2>&1) || true
if echo "$output" | grep -q "Total ecosystems found: 1" && ! echo "$output" | grep -q "npm"; then
  echo -e "${GREEN}PASS${NC}: ecosystems filter restricts scan to docker only"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: ecosystems filter did not restrict scan correctly"
  FAIL=$((FAIL + 1))
fi

# Test 12: ecosystems filter warns on and ignores unknown ecosystem names
output=$("$SCANNER" "$FIXTURES/multi-dir" "docker,made-up-eco" 2>&1) || true
if echo "$output" | grep -q "unknown ecosystem 'made-up-eco'" && echo "$output" | grep -q "Total ecosystems found: 1"; then
  echo -e "${GREEN}PASS${NC}: ecosystems filter warns on unknown ecosystem"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: ecosystems filter did not warn on unknown ecosystem"
  FAIL=$((FAIL + 1))
fi

# Test 13: docker-compose config must not satisfy a docker project
assert_fail "docker is not configured by a docker-compose entry" "$FIXTURES/docker-vs-compose" "1"

# Test 14: npm configured only for /app must not satisfy a root package.json
assert_fail "npm configured for another directory is missing at /" "$FIXTURES/wrong-directory" "1"

# Test 15: directories list (any key order) satisfies root npm and docker
assert_pass "directories list covers root" "$FIXTURES/directories-list"

# Test 16: an unreadable repo path is an error (exit 2), not a PASS
rc=0
output=$("$SCANNER" "$FIXTURES/does-not-exist" 2>&1) || rc=$?
if [[ "$rc" == "2" ]] && ! echo "$output" | grep -q "Result: PASS"; then
  echo -e "${GREEN}PASS${NC}: nonexistent repo path exits 2"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: nonexistent repo path should exit 2 without PASS (rc=$rc)"
  FAIL=$((FAIL + 1))
fi

# Test 16b: a filter with only unknown ecosystems is an error, not a PASS
rc=0
output=$("$SCANNER" "$FIXTURES/multi-dir" "made-up-eco" 2>&1) || rc=$?
if [[ "$rc" == "2" ]] && ! echo "$output" | grep -q "Result: PASS"; then
  echo -e "${GREEN}PASS${NC}: filter with only unknown ecosystems exits 2"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: filter with only unknown ecosystems should exit 2 without PASS (rc=$rc)"
  FAIL=$((FAIL + 1))
fi

# Test 16c: a failing scan prints a usable snippet for the missing ecosystem
assert_contains "Prints a dependabot.yml snippet for missing npm" "$FIXTURES/missing-config" 'package-ecosystem: "npm"'

# Test 17: exit codes are 0 for PASS and 1 for FAIL
rc=0; "$SCANNER" "$FIXTURES/npm-configured" >/dev/null 2>&1 || rc=$?
rc_fail=0; "$SCANNER" "$FIXTURES/missing-config" >/dev/null 2>&1 || rc_fail=$?
if [[ "$rc" == "0" && "$rc_fail" == "1" ]]; then
  echo -e "${GREEN}PASS${NC}: exit codes are 0 (pass) and 1 (missing)"
  PASS=$((PASS + 1))
else
  echo -e "${RED}FAIL${NC}: expected exit codes 0 and 1, got $rc and $rc_fail"
  FAIL=$((FAIL + 1))
fi

# Test 18: ecosystems added from the docs are detected
mkdir -p "$FIXTURES/new-eco"
echo "name := \"x\"" > "$FIXTURES/new-eco/build.sbt"
assert_detects_ecosystem "Detects sbt" "$FIXTURES/new-eco" "sbt"
rm -rf "$FIXTURES/new-eco"

echo ""
echo "=============================================="
echo "  Test Results: $PASS passed, $FAIL failed"
echo "=============================================="

if [[ $FAIL -gt 0 ]]; then
  exit 1
fi
