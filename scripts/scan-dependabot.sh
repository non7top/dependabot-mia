#!/bin/bash
# Dependabot Configuration Scanner
# Scans repository for project files and detects missing Dependabot configurations

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Repository root (default: current directory)
REPO_ROOT="${1:-.}"

# Remove trailing slash if present
REPO_ROOT="${REPO_ROOT%/}"

# Exit 2 (error) is distinct from 1 (missing configs) so callers can fail closed
if [[ ! -d "$REPO_ROOT" ]]; then
  echo "Error: repository path '$REPO_ROOT' is not a directory" >&2
  exit 2
fi

# Optional comma-separated list of ecosystems to restrict the scan to
# (leave empty to auto-detect across all supported ecosystems)
ECOSYSTEMS_FILTER="${2:-}"

# Supported ecosystems and their indicator files
declare -A ECOSYSTEM_INDICATORS=(
  ["npm"]="package.json"
  ["bun"]="bun.lockb|bun.lock"
  ["pip"]="requirements.txt|setup.py|setup.cfg|pyproject.toml|Pipfile|Pipfile.lock"
  ["bundler"]="Gemfile|Gemfile.lock"
  ["cargo"]="Cargo.toml|Cargo.lock"
  ["nuget"]="*.csproj|*.fsproj|*.vbproj|packages.config"
  ["composer"]="composer.json|composer.lock"
  ["gomod"]="go.mod|go.sum"
  ["gradle"]="build.gradle|build.gradle.kts|settings.gradle|settings.gradle.kts|gradle.properties"
  ["maven"]="pom.xml"
  ["docker"]="Dockerfile"
  ["docker-compose"]="docker-compose.yml|docker-compose.yaml|compose.yml|compose.yaml"
  ["github-actions"]=".github/workflows/*.yml|.github/workflows/*.yaml"
  ["terraform"]="*.tf"
  ["opentofu"]="*.tofu"
  ["bazel"]="BUILD|WORKSPACE|BUILD.bazel|WORKSPACE.bazel"
  ["conda"]="environment.yml|environment.yaml|conda.yaml"
  ["pub"]="pubspec.yaml|pubspec.lock"
  ["swift"]="Package.swift"
  ["gitsubmodule"]=".gitmodules"
  ["devcontainers"]="devcontainer.json|.devcontainer/devcontainer.json|.devcontainer.json"
  ["elm"]="elm.json"
  ["mix"]="mix.exs"
  ["helm"]="Chart.yaml|Chart.yml"
  ["julia"]="Project.toml|JuliaProject.toml"
  ["pre-commit"]=".pre-commit-config.yaml"
  ["uv"]="uv.lock"
  ["dotnet-sdk"]="*.csproj|*.fsproj|*.vbproj|global.json"
  ["rust-toolchain"]="rust-toolchain|rust-toolchain.toml"
  ["vcpkg"]="vcpkg.json|vcpkg-configuration.json"
  ["deno"]="deno.json|deno.jsonc|deno.lock"
  ["nix"]="flake.nix|flake.lock"
  ["sbt"]="build.sbt"
)

# Map ecosystem names to dependabot package-ecosystem values
declare -A ECOSYSTEM_MAP=(
  ["npm"]="npm"
  ["bun"]="bun"
  ["pip"]="pip"
  ["bundler"]="bundler"
  ["cargo"]="cargo"
  ["nuget"]="nuget"
  ["composer"]="composer"
  ["gomod"]="gomod"
  ["gradle"]="gradle"
  ["maven"]="maven"
  ["docker"]="docker"
  ["docker-compose"]="docker-compose"
  ["github-actions"]="github-actions"
  ["terraform"]="terraform"
  ["opentofu"]="opentofu"
  ["bazel"]="bazel"
  ["conda"]="conda"
  ["pub"]="pub"
  ["swift"]="swift"
  ["gitsubmodule"]="gitsubmodule"
  ["devcontainers"]="devcontainers"
  ["elm"]="elm"
  ["mix"]="mix"
  ["helm"]="helm"
  ["julia"]="julia"
  ["pre-commit"]="pre-commit"
  ["uv"]="uv"
  ["dotnet-sdk"]="dotnet-sdk"
  ["rust-toolchain"]="rust-toolchain"
  ["vcpkg"]="vcpkg"
  ["deno"]="deno"
  ["nix"]="nix"
  ["sbt"]="sbt"
)

# Function to check if indicator files exist in a directory
check_ecosystem_in_dir() {
  local ecosystem="$1"
  local indicators="$2"
  local search_dir="$3"
  local IFS='|'

  read -ra PATTERNS <<< "$indicators"

  for pattern in "${PATTERNS[@]}"; do
    if [[ "$pattern" == */* ]]; then
      # Pattern contains path separator, use -wholename
      if grep -q . < <(find "$search_dir" -maxdepth 3 -wholename "*/$pattern" -type f 2>/dev/null); then
        return 0
      fi
    else
      # Simple filename pattern, use -name
      if grep -q . < <(find "$search_dir" -maxdepth 1 -name "$pattern" -type f 2>/dev/null); then
        return 0
      fi
    fi
  done

  return 1
}

# Prints one "ecosystem|directory" line per entry under `updates:`; an entry
# without directory/directories counts as "/". Handles `directory`, a
# `directories` block list or flow list, and any key order within an entry.
parse_dependabot_pairs() {
  awk '
    function clean(v) {
      gsub(/\r/, "", v)
      sub(/[ \t]+#.*$/, "", v)
      gsub(/^[ \t]+|[ \t]+$/, "", v)
      gsub(/^["\047]|["\047]$/, "", v)
      return v
    }
    function flush(   i) {
      if (eco != "") {
        if (ndirs == 0) print eco "|/"
        for (i = 1; i <= ndirs; i++) print eco "|" dirs[i]
      }
      eco = ""; ndirs = 0; key = ""
    }
    function add_dirs(v,   n, parts, i) {
      if (v ~ /^\[/) {
        gsub(/[\[\]]/, "", v)
        n = split(v, parts, ",")
        for (i = 1; i <= n; i++) dirs[++ndirs] = clean(parts[i])
      } else if (clean(v) != "") {
        dirs[++ndirs] = clean(v)
      }
    }
    function handle_key(l,   k, v) {
      k = l; sub(/^ */, "", k); v = k
      sub(/:.*$/, "", k)
      sub(/^[^:]*:/, "", v)
      key = k
      if (k == "package-ecosystem") eco = clean(v)
      else if (k == "directory" || k == "directories") add_dirs(v)
    }
    /^updates:/ { inup = 1; next }
    inup && /^[^ \t#-]/ { flush(); inup = 0 }
    !inup { next }
    /^[ \t]*(#|\r?$)/ { next }
    {
      line = $0
      if (line ~ /^ *- +[A-Za-z_-]+:/) {
        d = index(line, "-")
        if (itemcol == 0) itemcol = d
        if (d == itemcol) {
          flush()
          sub(/-/, " ", line)
          match(line, /^ */); keycol = RLENGTH + 1
          handle_key(line); next
        }
      }
      match(line, /^ */)
      if (RLENGTH + 1 == keycol && line ~ /^ *[A-Za-z_-]+:/) { handle_key(line); next }
      if (key == "directories" && line ~ /^ *- /) { v = line; sub(/^ *- */, "", v); add_dirs(v) }
    }
    END { flush() }
  ' "$1"
}

# Function to check if ecosystem is configured in dependabot.yml for a specific directory
is_configured_for_dir() {
  local ecosystem="$1"
  local dir="$2"
  local pkg_ecosystem="${ECOSYSTEM_MAP[$ecosystem]:-$ecosystem}"
  local pair pattern

  for pair in "${CONFIGURED_PAIRS[@]}"; do
    [[ "${pair%%|*}" == "$pkg_ecosystem" ]] || continue
    pattern="${pair#*|}"
    # shellcheck disable=SC2053
    if [[ "$dir" == $pattern ]]; then
      return 0
    fi
  done

  return 1
}

# Function to get dependabot config snippet for ecosystem
get_config_snippet() {
  local ecosystem="$1"
  local dir="$2"
  local pkg_ecosystem="${ECOSYSTEM_MAP[$ecosystem]:-$ecosystem}"

  case "$ecosystem" in
    "npm"|"bun")
      cat << EOF
  - package-ecosystem: "${pkg_ecosystem}"
    directory: "${dir}"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 10
EOF
      ;;
    "pip"|"conda"|"uv")
      cat << EOF
  - package-ecosystem: "${pkg_ecosystem}"
    directory: "${dir}"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 10
EOF
      ;;
    "gomod")
      cat << EOF
  - package-ecosystem: "gomod"
    directory: "${dir}"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 10
EOF
      ;;
    "docker"|"docker-compose")
      cat << EOF
  - package-ecosystem: "${pkg_ecosystem}"
    directory: "${dir}"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 5
EOF
      ;;
    "github-actions")
      cat << EOF
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 5
EOF
      ;;
    "terraform"|"opentofu")
      cat << EOF
  - package-ecosystem: "${pkg_ecosystem}"
    directory: "${dir}"
    schedule:
      interval: "weekly"
    open-pull-requests-limit: 5
EOF
      ;;
    *)
      cat << EOF
  - package-ecosystem: "${pkg_ecosystem}"
    directory: "${dir}"
    schedule:
      interval: "weekly"
EOF
      ;;
  esac
}

echo "=============================================="
echo "  Dependabot Configuration Scanner"
echo "=============================================="
echo ""
echo "Scanning repository: $REPO_ROOT"
echo "Date: $(date -u)"
echo ""

# Check if dependabot.yml (or .yaml) exists
declare -a CONFIGURED_PAIRS=()
DEPENDABOT_FILE=""
for candidate in "$REPO_ROOT/.github/dependabot.yml" "$REPO_ROOT/.github/dependabot.yaml"; do
  if [[ -f "$candidate" ]]; then
    DEPENDABOT_FILE="$candidate"
    break
  fi
done

if [[ -n "$DEPENDABOT_FILE" ]]; then
  echo -e "${GREEN}Found${NC} .github/$(basename "$DEPENDABOT_FILE")"
  echo ""
  mapfile -t CONFIGURED_PAIRS < <(parse_dependabot_pairs "$DEPENDABOT_FILE")
else
  echo -e "${YELLOW}Missing${NC} .github/dependabot.yml"
  echo ""
fi

echo "----------------------------------------------"
echo "  Scanning for Project Files"
echo "----------------------------------------------"
echo ""

# Determine which ecosystems to scan for: either the full supported set,
# or a user-provided subset (via ECOSYSTEMS_FILTER)
if [[ -n "$ECOSYSTEMS_FILTER" ]]; then
  declare -a ECOSYSTEMS_TO_CHECK=()
  IFS=',' read -ra REQUESTED_ECOSYSTEMS <<< "$ECOSYSTEMS_FILTER"
  for requested in "${REQUESTED_ECOSYSTEMS[@]}"; do
    requested="$(echo "$requested" | xargs)"
    [[ -z "$requested" ]] && continue
    if [[ -v "ECOSYSTEM_INDICATORS[$requested]" ]]; then
      ECOSYSTEMS_TO_CHECK+=("$requested")
    else
      echo -e "${YELLOW}Warning${NC}: unknown ecosystem '$requested' ignored"
    fi
  done
  echo ""
  if [[ ${#ECOSYSTEMS_TO_CHECK[@]} -eq 0 ]]; then
    echo "Error: none of the requested ecosystems '$ECOSYSTEMS_FILTER' is supported" >&2
    exit 2
  fi
else
  ECOSYSTEMS_TO_CHECK=("${!ECOSYSTEM_INDICATORS[@]}")
fi

# Track results
declare -a FOUND_RESULTS=()
declare -a MISSING_RESULTS=()
declare -a MISSING_PAIRS=()
TOTAL_ECOSYSTEMS=0
MISSING_COUNT=0

# First check root directory
for ecosystem in "${ECOSYSTEMS_TO_CHECK[@]}"; do
  if check_ecosystem_in_dir "$ecosystem" "${ECOSYSTEM_INDICATORS[$ecosystem]}" "$REPO_ROOT"; then
    TOTAL_ECOSYSTEMS=$((TOTAL_ECOSYSTEMS + 1))
    local_dir="/"

    if is_configured_for_dir "$ecosystem" "$local_dir"; then
      FOUND_RESULTS+=("  ${GREEN}Configured${NC}: $ecosystem (directory: $local_dir)")
    else
      MISSING_RESULTS+=("  ${RED}Missing${NC}: $ecosystem (directory: $local_dir)")
      MISSING_PAIRS+=("$ecosystem|$local_dir")
      MISSING_COUNT=$((MISSING_COUNT + 1))
    fi
  fi
done

# Print results
if [[ $TOTAL_ECOSYSTEMS -eq 0 ]]; then
  echo -e "${BLUE}No supported project ecosystems detected${NC}"
  echo ""
  echo "----------------------------------------------"
  echo "  Scan Summary"
  echo "----------------------------------------------"
  echo ""
  echo "Total ecosystems found: 0"
  echo "Result: PASS"
  exit 0
fi

for result in "${FOUND_RESULTS[@]}"; do
  echo -e "$result"
done

for result in "${MISSING_RESULTS[@]}"; do
  echo -e "$result"
done

echo ""
echo "----------------------------------------------"
echo "  Scan Summary"
echo "----------------------------------------------"
echo ""
echo "Total ecosystems found: $TOTAL_ECOSYSTEMS"
echo "Configured: $((TOTAL_ECOSYSTEMS - MISSING_COUNT))"
echo "Missing: $MISSING_COUNT"

if [[ $MISSING_COUNT -gt 0 ]]; then
  echo ""
  echo -e "${RED}Result: FAIL${NC}"
  echo ""
  echo "Recommended dependabot.yml additions:"
  echo ""

  for pair in "${MISSING_PAIRS[@]}"; do
    get_config_snippet "${pair%%|*}" "${pair#*|}"
    echo ""
  done
  exit 1
else
  echo ""
  echo -e "${GREEN}Result: PASS${NC}"
  echo "All detected ecosystems are configured in dependabot.yml"
  exit 0
fi
