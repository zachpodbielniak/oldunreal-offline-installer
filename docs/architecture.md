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

### `lib/mods.sh`

Mod download, extraction, and installation:

- **Validation:** `is_valid_archive <file>` — checks magic bytes (ZIP `PK`, 7z, RAR `Rar!`, PE `MZ`, gzip, bzip2) to detect HTML 200 error pages masquerading as downloads
- **Download:** `download_mod_best_effort <name> <output_path> <url...>` — tries each URL in order, validates magic bytes after download, returns 0 on all failures (graceful, never aborts)
- **Extraction:** `extract_mod_archive <archive> <dest>` — handles `.zip`, `.7z`, `.rar`, `.tar.gz`, `.tar.bz2`, `.tar`, `.exe` (innoextract first, 7z fallback)
- **Texture install:** `install_texture_pack <mods_dir> <game_dir> <quality>` — copies all `.utx` files from `mods/textures_<quality>/` directly into `game/Textures/` (flattened, ignores nested subdirs)
- **Status:** `check_mods_downloaded <archive_dir>` — returns 0 if `mods/` subdir exists with at least one file
- **Mod install:** `install_mod_archive <name> <archive> <dest>` — extracts to staging, auto-unwraps all non-game-dir top-level wrapper directories, then copies to dest

#### Auto-unwrap logic in `install_mod_archive`

After extraction to a staging directory, every top-level directory that is **not** a known game directory is merged up to the staging root (its contents moved up, the wrapper removed). Known game directories that are left in place: `Maps`, `System`, `System64`, `SystemARM64`, `Textures`, `Music`, `Sounds`, `Animations`, `StaticMeshes`, `Help`, `Manual`, `Web`, `ForceFeedback`, `KarmaData`, `Benchmark`, `Speech`.

This handles:
- Single wrapper archives: `Infiltration/{Maps,System,...}` → contents moved to root
- Mixed archives: `ChaosUT2/` (unknown, unwrapped) + `System/` (known, kept) in same archive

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

### Mod Sources

| Game | Mod | Source | Notes |
|------|-----|--------|-------|
| Unreal Gold | HD Textures 4K v3.5 | MediaFire (OldUnreal.com) | v3.0 fallback URL included |
| UT99 | Bonus Packs 1-3 | Unreal Archive CDN (NA + EU OVH) | |
| UT99 | HD Textures 4K v3.5.1 | MediaFire (OldUnreal.com) | v3.0 fallback URL included |
| UT99 | Nali Weapons 3 Final | Unreal Archive CDN | |
| UT99 | Monster Hunt v613 | GitHub `shrimpza/monsterhunt` + Unreal Archive CDN | Tag is `releases/v613` |
| UT99 | Rocket Arena UT 1.60 | Unreal Archive CDN | |
| UT99 | Infiltration v2.9 | Unreal Archive CDN | TC mod; launched separately via `-ini=Infiltration.ini` |
| UT2004 | ECE Bonus Pack v1.0 | Unreal Archive CDN | `tar.bz2` format, no innoextract needed |
| UT2004 | ChaosUT2 Evolution v3.76 | chaoticdreams.org | |
| UT2004 | Ballistic Weapons v2.1 | Unreal Archive CDN | v2.5 is ModDB-only (403) |
| UT2004 | Killing Floor v2.52 | ModDB | Always fails (403); graceful skip |
| UT2004 | ONS Bonus Map Pack | Unreal Archive CDN | |
| UT2004 | ONS Torlan Map Pack | Unreal Archive CDN | |

All mod downloads are best-effort: failures are logged and the script continues.

## Installation Flow

### Unreal Gold

```
ISO → 7z extract to staging (exclude Windows/i18n files)
    → Correct casing (UPPERCASE → ProperCase)
    → Apply Linux patch (tar)
    → Remove extra i18n files
    → [optional] Install HD texture pack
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
ISO → 7z extract directly to dest (exclude Windows/setup/non-English i18n files)
    → Extract Bonus Pack 4 (7z)
    → Apply Linux patch (tar)
    → Decompress .uz maps (ucc-bin from patch)
    → Copy DM-Cybrosis][.unr → DOM-Cybrosis][.unr
    → Remove non-English i18n files
    → [optional] Install mods (see below)
```

The UT99 ISO already uses proper casing, so no staging is needed. The `.uz` compressed maps require `ucc-bin` (shipped in the patch) to decompress. The Cybrosis map fix provides the Domination variant that references the Deathmatch map file.

**ucc-bin location** depends on architecture:
- x86_64: `System64/ucc-bin-amd64`
- aarch64: `SystemARM64/ucc-bin-arm64`

**Important `.int` note:** In UT99 (Unreal Engine 1), `.int` files are the **English** locale. They must NOT be excluded from ISO extraction. Only actual translation extensions are excluded: `.det` `.frt` `.est` `.itt` `.nlt` `.ptt` `.rut` `.ctt` etc.

#### UT99 mod installation sequence

```
Backup Entry.unr
→ Install Bonus Packs 1-3 (BP2 → Maps/, BP1+BP3 → game root)
→ Install HD texture pack
→ Install Nali Weapons 3, Monster Hunt, Rocket Arena UT, Infiltration
→ Re-apply Linux patch  ← restores UWindow.u/UMenu.u downgraded by Infiltration
→ Restore Entry.unr     ← Infiltration overwrites with TC version needing Credits.u
→ Normalize case dirs   ← merges lowercase 'system/', 'textures/', 'sound/', etc.
```

**Why patch re-apply:** Infiltration v2.9 ships 2002-era `UWindow.u` and `UMenu.u` that pre-date `MouseWheelUp` support added by OldUnreal. Re-applying the patch after all mods restores the correct versions.

**Why Entry.unr backup/restore:** Infiltration's `Entry.unr` references `Credits.Base` (an Infiltration-only package) which is not available in the archive. The original `Entry.unr` comes from the ISO as `Entry.unr.uz` (decompressed in Step 5). The patch does **not** include `Entry.unr`, so it cannot be restored by the patch re-apply. A pre-mod backup is explicitly restored instead.

**Infiltration launch:** With the base game restored, Infiltration is launched separately:
```bash
./System64/ut-bin-amd64 -ini=Infiltration.ini
```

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
    → [optional] Install mods (see below)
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

#### UT2004 mod installation sequence

```
Install ECE Bonus Pack
→ Install ChaosUT2 Evolution, Ballistic Weapons, Killing Floor
→ Install ONS Bonus Map Pack → Maps/   (loose .ut2 files)
→ Install ONS Torlan Map Pack          (explicit dir mapping)
→ Normalize case dirs
```

**ONS Torlan special handling:** The archive has `ONS-Torlan-MapPack/{maps,music,sound,static mesh,textures}/` — directory names that don't match game dir names (`sound` ≠ `Sounds`, `static mesh` ≠ `StaticMeshes`). The install script handles this with an explicit mapping rather than the generic `install_mod_archive`.

**Case normalization:** Mods may extract to lowercase or differently-named directories on Linux (e.g., `sound/`, `static mesh/`). A post-install step merges all known variants into the correct PascalCase game dirs using an explicit mapping table.

**Wrong-game detection:** Each install script checks for the other games' ISOs in the source dir and prints a helpful error suggesting the correct script.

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

Files excluded during extraction (Windows-only, setup, non-English localization):

### Unreal Gold
```
SYSTEM/Unreal.ini  SYSTEM/User.ini  SYSTEM/*.bat  SYSTEM/*.dll  SYSTEM/*.exe
AUTORUN.INF  AUTOPLAY.EXE  SETUP.EXE  UNINSTAL.EXE  DIRECTX7  MANUALS/Acrobat
SYSTEMLOCALIZED  SYSTEM/*.ctt *.det *.elt *.est *.frt *.itt *.nlt *.ptt *.rut
```
*(Unreal Gold uses UPPERCASE dirs; `.int` is the English locale and is intentionally kept — same as UT99. The OldUnreal patch additionally provides `.int` files in `SystemLocalized/int/`, but UE1 looks for them in `System/` first.)*

### UT99
```
System/UnrealTournament.ini  System/User.ini  System/*.bat *.dll *.exe
Autorun.inf  Setup.exe  DirectX7  GameSpy  Microsoft  NetGamesUSA.com  System400
System/*.ctt *.det *.elt *.est *.frt *.itt *.nlt *.ptt *.rut
```
**Note:** `.int` is intentionally NOT excluded for UT99 — it is the English locale format in Unreal Engine 1. Excluding it would make the game unlaunchable.

### UT2004
```
AutoRunData  Disk1/layout.bin  Disk1/Setup.*  Disk1/setup.*  SoNow  *.*
```
(UT2004 excludes top-level files and setup data; game content is inside CAB archives)
