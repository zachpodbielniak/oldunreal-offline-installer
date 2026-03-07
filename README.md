# oldunreal-archive

Preservation scripts for [OldUnreal](https://oldunreal.com) game installers. Downloads and archives the game ISOs, patches, and bonus packs for Unreal Gold, Unreal Tournament 99 (GOTY), and Unreal Tournament 2004 — then installs them from local copies without network access.

These games were made freely available by OldUnreal with blessing from Epic Games. This project exists to ensure these assets remain accessible if the original mirrors ever go offline.

## Quick Start

```bash
# Download everything (ISOs, patches, bonus packs)
./scripts/download_all.sh

# Install from local archive
./scripts/install_unreal.sh  -s ./archive/unreal_gold
./scripts/install_ut99.sh    -s ./archive/ut99
./scripts/install_ut2004.sh  -s ./archive/ut2004
```

## What Gets Archived

| Game | ISO | Patches | Extras |
|------|-----|---------|--------|
| Unreal Gold | `UNREAL_GOLD.ISO` (645 MB) | Linux + Windows | — |
| UT99 GOTY | `UT_GOTY_CD1.ISO` (619 MB) | Linux (amd64, arm64, x86) + Windows | Bonus Pack 4 |
| UT2004 | `UT2004.ISO` (~2.8 GB) | Linux + Windows | Pre-compiled `unshield` binaries |

All files are verified with SHA256 checksums. A `SHA256SUMS` manifest is generated in each game's archive directory.

## Requirements

**Download scripts:** `bash 5+`, `curl` or `wget`, `jq` or `yq`

**Install scripts:** `bash 5+`, `7z` or `7zz`, `tar`, `unshield` (UT2004 only — auto-resolved from archive or downloaded)

## Documentation

- [Usage Guide](docs/usage.md) — All script options, examples, and workflows
- [Architecture](docs/architecture.md) — How the scripts work, source analysis, file formats
- [Maintenance](docs/maintenance.md) — Updating URLs, troubleshooting, adding new games

## Project Structure

```
scripts/
    lib/
        common.sh           # Logging, deps, prompts, arch detection
        download.sh          # Download with mirrors, SHA256 verification
        github_patches.sh    # GitHub releases API interaction
    download_all.sh          # Download all games (wrapper)
    download_unreal.sh       # Download Unreal Gold assets
    download_ut99.sh         # Download UT99 assets
    download_ut2004.sh       # Download UT2004 assets
    install_unreal.sh        # Install Unreal Gold from local archive
    install_ut99.sh          # Install UT99 from local archive
    install_ut2004.sh        # Install UT2004 from local archive
archive/                     # Created by download scripts
    unreal_gold/
    ut99/
    ut2004/
```

## License

[AGPLv3](LICENSE)
