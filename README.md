# Dependabot Configuration Scanner

A **reusable GitHub Action** that automatically scans repositories for missing Dependabot configurations based on detected project files and ecosystems.

![GitHub Actions](https://img.shields.io/badge/GitHub%20Actions-Composite-blue)
![License](https://img.shields.io/github/license/non7top/dependabot-mia)
![GitHub release (latest by date)](https://img.shields.io/github/v/release/non7top/dependabot-mia)

## Features

- **30+ supported ecosystems** - From npm to vcpkg
- **Root-level detection** - Scans the repository root for project files
- **Exact matching** - An ecosystem counts as configured only when `dependabot.yml` has an entry for that ecosystem and that directory (`directory` or `directories`)
- **Auto issue/PR creation** - Creates (or updates the open) issue, or opens a PR, with suggested changes; the workflow fails afterwards if `fail-on-missing` is set
- **Fails closed** - A scanner error (for example an unreadable path) fails the action instead of reporting PASS
- **Configurable behavior** - Control failure, issue creation, and PR generation
- **Action outputs** - Expose scan results for downstream workflow steps
- **Docs check** - Monthly comparison with the official GitHub docs; opens an issue when GitHub lists an ecosystem the scanner lacks

## Supported Ecosystems

| Ecosystem | Indicator Files |
|-----------|----------------|
| npm | package.json |
| bun | bun.lockb, bun.lock |
| pip | requirements.txt, setup.py, pyproject.toml, Pipfile |
| bundler | Gemfile |
| cargo | Cargo.toml |
| nuget | *.csproj, *.fsproj, packages.config |
| composer | composer.json |
| gomod | go.mod |
| gradle | build.gradle, settings.gradle |
| maven | pom.xml |
| docker | Dockerfile |
| docker-compose | docker-compose.yml |
| github-actions | .github/workflows/*.yml |
| terraform | *.tf |
| opentofu | *.tofu |
| bazel | BUILD, WORKSPACE |
| conda | environment.yml |
| pub | pubspec.yaml |
| swift | Package.swift |
| gitsubmodule | .gitmodules |
| devcontainers | devcontainer.json |
| elm | elm.json |
| mix | mix.exs |
| helm | Chart.yaml |
| julia | Project.toml |
| pre-commit | .pre-commit-config.yaml |
| uv | uv.lock |
| dotnet-sdk | *.csproj, global.json |
| rust-toolchain | rust-toolchain.toml |
| vcpkg | vcpkg.json |
| deno | deno.json, deno.jsonc, deno.lock |
| nix | flake.nix, flake.lock |
| sbt | build.sbt |

## Usage

### Basic

```yaml
- name: Scan for missing Dependabot configs
  uses: non7top/dependabot-mia@v1
```

### Full Example

```yaml
name: Dependabot Scan

on:
  schedule:
    - cron: '0 8 * * 1'
  workflow_dispatch:

permissions:
  contents: write
  issues: write
  pull-requests: write

jobs:
  scan:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Run scanner
        id: scanner
        uses: non7top/dependabot-mia@v1
        with:
          fail-on-missing: 'true'
          create-issue: 'true'
          create-pr: 'false'
          labels: 'dependabot-scan,security'
```

### CI Integration

```yaml
- name: Check Dependabot config
  uses: non7top/dependabot-mia@v1
  with:
    fail-on-missing: 'true'
    create-issue: 'false'
    create-pr: 'false'
```

## Inputs

| Input | Description | Required | Default |
|-------|-------------|----------|---------|
| `ecosystems` | Comma-separated list to check (empty = auto-detect) | false | `''` |
| `fail-on-missing` | Fail workflow if missing configs detected | false | `'true'` |
| `create-issue` | Create GitHub issue for missing configs | false | `'true'` |
| `create-pr` | Create PR with suggested changes | false | `'false'` |
| `labels` | Labels for created issues | false | `'dependabot-scan,security,good-first-issue'` |
| `branch-name` | Branch name for PR creation | false | `'dependabot-mia/scan-${{ github.run_id }}'` |
| `token` | GitHub token | false | `${{ github.token }}` |

## Outputs

| Output | Description |
|--------|-------------|
| `scan-result` | `PASS` or `FAIL` |
| `found-ecosystems` | Count of detected ecosystems |
| `missing-ecosystems` | Count of missing configurations |
| `scan-output` | Full scanner output |

## Example Output

```
==============================================
  Dependabot Configuration Scanner
==============================================

Scanning repository: .
Date: 2026-04-04

Found .github/dependabot.yml

----------------------------------------------
  Scanning for Project Files
----------------------------------------------

  Configured: github-actions (directory: /)
  Missing: docker (directory: /)
  Missing: npm (directory: /)

----------------------------------------------
  Scan Summary
----------------------------------------------

Total ecosystems found: 3
Configured: 1
Missing: 2

Result: FAIL
```

## Local Testing

```bash
git clone https://github.com/non7top/dependabot-mia.git
cd dependabot-mia
chmod +x scripts/scan-dependabot.sh
./scripts/scan-dependabot.sh /path/to/repo
```

Exit codes: `0` all detected ecosystems are configured, `1` configurations are missing, `2` the scan could not run.

Run the unit tests with `./tests/run-tests.sh`.

## License

MIT - see [LICENSE](LICENSE)

## Check Ecosystems Against the Docs

Compare the scanner with the ecosystems in GitHub's official Dependabot docs:

```yaml
- name: Check ecosystems
  uses: non7top/dependabot-mia/update-ecosystems@v1
  with:
    create-issue: 'true'
```

It opens (or updates) one issue listing ecosystems the scanner does not know. They need indicator files added by hand in `scripts/scan-dependabot.sh`. The step fails if the docs page can't be fetched or parsed. The included workflow runs it monthly.
