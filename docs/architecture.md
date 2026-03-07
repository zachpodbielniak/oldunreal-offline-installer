# Architecture

## Overview

This project consists of two sets of scripts:

1. **Download scripts** — Fetch game assets from mirrors and GitHub, verify checksums, store locally
2. **Install scripts** — Extract and set up games entirely from the local archive

Both share a common library layer under `scripts/lib/`.

## Shared Libraries

### `lib/common.sh`

General-purpose utilities:

- **Logging:** `log_info`, `log_error`, `log_step`, `log_success`, `log_fatal`
- **Dependency checking:** `check_dep` (single command), `check_dep_any` (first available from list)
- **Filesystem:** `ensure_dir` (mkdir -p with error handling)
- **User interaction:** `prompt_yesno` (yes/no prompt, returns 0/1)
- **Architecture:** `detect_arch` (returns `x86_64` or `aarch64`), `detect_7z` (finds `7z` or `7zz`)
- **XDG:** `create_desktop_entry` (writes `.desktop` files for app menus and desktop shortcuts)
- **License:** `print_license` (AGPLv3 text)

All libraries use include guards to prevent double-sourcing.

### `lib/download.sh`

Download and verification:

- **SHA256:** `compute_sha256` (uses `sha256sum` or `shasum -a 256`)
- **Verification:** `verify_file` (checks hash and optionally size; supports `;;`-separated multiple valid hashes for UT2004's dual-ISO situation), `file_already_valid` (checks existence + verification, with logging)
- **Download:** `download_file` (single URL), `download_with_mirrors` (tries mirrors in order with verification)
- **Tool detection:** Prefers `aria2c` → `curl` → `wget2` → `wget`
- **Checksums:** `generate_checksums` (creates SHA256SUMS manifest for a directory)
- **GitHub auth:** Automatically adds `Authorization` header for `github.com` URLs when `GITHUB_TOKEN`/`GH_TOKEN` is set

### `lib/github_patches.sh`

GitHub releases API interaction:

- **Fetching:** `fetch_releases_json` (GET with auth support, saves JSON to file)
- **Parsing:** `extract_patch_assets` (jq/yq filter on saved JSON, outputs `filename|url|size` lines; handles both single-release and array-of-releases responses)
- **Downloading:** `download_all_patches` (downloads all assets matching given filter suffixes)

## Download Sources

### Game ISOs

| Game | Primary Mirrors | Backup Mirror |
|------|----------------|---------------|
| Unreal Gold | `files{,2,3}.oldunreal.net/UNREAL_GOLD.ISO` | `archive.org/download/totallyunreal/UNREAL_GOLD.ISO` |
| UT99 | `files{,2,3}.oldunreal.net/UT_GOTY_CD1.ISO` | `archive.org/download/ut-goty/UT_GOTY_CD1.iso` |
| UT2004 | `files{,2,3}.oldunreal.net/UT2004.ISO` | `archive.org/download/ut-2004/UT2004.ISO` |

**UT2004 special case:** The archive.org ISO is a different version (3.49 GB vs 2.79 GB) with a different SHA256 hash. Both are valid game ISOs. The download script tries primary mirrors first. The install script accepts either checksum.

### Bonus Pack (UT99 only)

`utbonuspack4-zip.7z` is available from `files{,2,3}.oldunreal.net`.

### Patches (GitHub Releases)

| Game | GitHub Repository | API Endpoint |
|------|------------------|--------------|
| Unreal Gold | `OldUnreal/Unreal-testing` | `/releases` (array) |
| UT99 | `OldUnreal/UnrealTournamentPatches` | `/releases/latest` (single object) |
| UT2004 | `OldUnreal/UT2004Patches` | `/releases` (array) |

The scripts download the latest release's assets. For array endpoints, `[0]` (most recent) is used.

**Architecture naming:** OldUnreal patches use `amd64`/`arm64` in filenames, not `x86_64`/`aarch64`. The install scripts map between both conventions when searching for patches.

### unshield Binaries (UT2004 only)

Pre-compiled static binaries from `OldUnreal/FullGameInstallers` repo:

- `Linux/deps/unshield-amd64`
- `Linux/deps/unshield-arm64`

## Installation Flow

### Unreal Gold

```
ISO → 7z extract to staging (exclude Windows/i18n files)
    → Correct casing (UPPERCASE → ProperCase)
    → Apply Linux patch (tar)
    → Remove extra i18n files
```

The ISO uses all-uppercase directory names (`SYSTEM`, `MAPS`, etc.) but the game expects ProperCase (`System`, `Maps`). The installer copies from staging with corrected names.

**Casing map:**
```
HELP → Help       MANUALS → Manuals    MAPS → Maps
MUSIC → Music     SOUNDS → Sounds      SYSTEM → System
TEXTURES → Textures
```

### UT99

```
ISO → 7z extract directly to dest (exclude Windows/setup/i18n files)
    → Extract Bonus Pack 4 (7z)
    → Apply Linux patch (tar)
    → Decompress .uz maps (ucc-bin from patch)
    → Copy DM-Cybrosis][.unr → DOM-Cybrosis][.unr
    → Remove extra i18n files
```

The UT99 ISO already uses proper casing, so no staging is needed. The `.uz` compressed maps require `ucc-bin` (shipped in the patch) to decompress. The Cybrosis map fix provides the Domination variant that references the Deathmatch map file.

**ucc-bin location** depends on architecture:
- x86_64: `System64/ucc-bin-amd64`
- aarch64: `SystemARM64/ucc-bin-arm64`

### UT2004

```
ISO → 7z extract to staging (multi-disc structure)
    → Symlink .cab/.hdr from Disk*/ into staging/Cabs/
    → unshield extract data1.cab → staging/Data/
    → Install files (map All_* folders → game folders)
    → Remove Windows binaries from extracted data
    → Clean up staging
    → Apply Linux patch (tar)
    → Fix MainMenuClass in UT2004.ini
```

The UT2004 ISO contains a Windows installer with multi-disc CAB archives. The extraction process:

1. 7z extracts the ISO's disc directories (`Disk1/`, `Disk2/`, etc.)
2. All `.cab` and `.hdr` files are symlinked into a single `Cabs/` directory
3. `unshield` reads the CAB chain starting from `data1.cab` and extracts all files
4. The extracted data uses install group names (e.g., `All_Maps`, `All_Textures`) that must be mapped to proper game directories

**Folder mapping:**
```
All_Animations → Animations     All_Benchmark → Benchmark
All_ForceFeedback → ForceFeedback  All_Help → Help
All_KarmaData → KarmaData      All_Maps → Maps
All_Music → Music               All_StaticMeshes → StaticMeshes
All_Textures → Textures         All_Web → Web
All_UT2004.EXE → System        English_Manual → Manual
English_Sounds_Speech_System_Help → <game root>
US_License.int → System         (archive.org ISO only)
```

**MainMenuClass fix:** The default `UT2004.ini` references `GUI2K4.UT2K4MainMenu` which needs to be replaced with `GUI2K4.UT2K4MainMenuWS` for the widescreen-aware menu.

## File Checksums

### ISOs

| File | Size (bytes) | SHA256 |
|------|-------------|--------|
| `UNREAL_GOLD.ISO` | 676,734,976 | `7e360d0cc9e5533f38859819fd3cbfea7c475ecd428f9f433b5f8e1d5742cbca` |
| `UT_GOTY_CD1.ISO` | 649,633,792 | `e184984ca88f001c5ddd52035d76cd64e266e26c74975161b5ed72366c74704f` |
| `UT2004.ISO` (primary) | 2,995,322,880 | `43e9182ae20bcbc0f6f4588fee6c1b336c261f1465403118a1973b09b1a22541` |
| `UT2004.ISO` (archive.org) | 3,751,510,016 | `7ae95242aa23d5e31b353811e1e920a4377fa53cf728b8edcb17006b7f3c4e97` |

### Bonus Pack

| File | Size (bytes) | SHA256 |
|------|-------------|--------|
| `utbonuspack4-zip.7z` | 11,268,844 | `5b7a1080724a122a596c226c50d4dc7c2d7636ceaf067e9c12112014a170ffba` |

Patch checksums are not hardcoded since they change with each release. The `SHA256SUMS` manifest generated by the download scripts captures the checksums of all downloaded files at the time of archival.

## ISO Extraction Exclusions

Files excluded during extraction (Windows-only, setup, localization):

### Unreal Gold
```
SYSTEM/Unreal.ini  SYSTEM/User.ini  SYSTEM/*.bat  SYSTEM/*.dll  SYSTEM/*.exe
AUTORUN.INF  AUTOPLAY.EXE  SETUP.EXE  UNINSTAL.EXE  DIRECTX7  MANUALS/Acrobat
SYSTEMLOCALIZED  SYSTEM/*.ctt *.det *.elt *.est *.frt *.int *.itt *.nlt *.ptt *.rut
```

### UT99
```
System/UnrealTournament.ini  System/User.ini  System/*.bat *.dll *.exe
Autorun.inf  Setup.exe  DirectX7  GameSpy  Microsoft  NetGamesUSA.com  System400
System/*.ctt *.det *.elt *.est *.frt *.int *.itt *.nlt *.ptt *.rut
```

### UT2004
```
AutoRunData  Disk1/layout.bin  Disk1/Setup.*  Disk1/setup.*  SoNow  *.*
```
(UT2004 excludes top-level files and setup data; game content is inside CAB archives)
