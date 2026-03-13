# Usage Guide

## Download Scripts

Download scripts fetch game assets from OldUnreal mirrors and GitHub, verify checksums, and store everything locally for preservation.

### download_all.sh

Downloads assets for all three games in one run.

```bash
./scripts/download_all.sh [OPTIONS]
```

| Option | Description | Default |
|--------|-------------|---------|
| `-h`, `--help` | Show help | — |
| `--license` | Show AGPLv3 license | — |
| `-o`, `--output-dir` | Base output directory | `./archive` |
| `--games` | Comma-separated list of games to download | `unreal,ut99,ut2004` |
| `--include-mods` | Also download mods for all selected games | off |

**Examples:**

```bash
# Download everything to default location
./scripts/download_all.sh

# Only download UT99 and UT2004
./scripts/download_all.sh --games ut99,ut2004

# Download to external drive
./scripts/download_all.sh -o /mnt/backup/oldunreal

# Download game assets + mods
./scripts/download_all.sh --include-mods
```

### Per-Game Download Scripts

Each game has its own download script with the same interface:

```bash
./scripts/download_unreal.sh  [-o <output_dir>] [--include-mods]
./scripts/download_ut99.sh    [-o <output_dir>] [--include-mods]
./scripts/download_ut2004.sh  [-o <output_dir>] [--include-mods]
```

| Option | Description | Default |
|--------|-------------|---------|
| `-h`, `--help` | Show help | — |
| `--license` | Show AGPLv3 license | — |
| `-o`, `--output-dir` | Output directory | `./archive/<game>` |
| `--include-mods` | Also download mods into `<output-dir>/mods/` | off |

**What each downloads:**

#### Unreal Gold (`download_unreal.sh`)
- `UNREAL_GOLD.ISO` — Game disc image (676 MB)
- `patches/` — Linux and Windows patches from [OldUnreal/Unreal-testing](https://github.com/OldUnreal/Unreal-testing/releases)
- `patch_metadata.json` — Raw GitHub releases API response
- `mods/` *(--include-mods)* — HD Textures 4K v3.5 (~5 GB, MediaFire/OldUnreal.com)

#### UT99 (`download_ut99.sh`)
- `UT_GOTY_CD1.ISO` — Game disc image (619 MB)
- `utbonuspack4-zip.7z` — Bonus Pack 4 (10.7 MB)
- `patches/` — Per-architecture Linux patches (amd64, arm64, x86) and Windows patch from [OldUnreal/UnrealTournamentPatches](https://github.com/OldUnreal/UnrealTournamentPatches/releases)
- `patch_metadata.json` — Raw GitHub releases API response
- `mods/` *(--include-mods)* — Bonus Packs 1-3, HD Textures 4K v3.5.1, Nali Weapons 3, Monster Hunt v613, Rocket Arena UT 1.60, Infiltration v2.9, ChaosUT v1.1, Thievery UT v1.7.5

#### UT2004 (`download_ut2004.sh`)
- `UT2004.ISO` — Game disc image (~2.8 GB)
- `patches/` — Linux and Windows patches from [OldUnreal/UT2004Patches](https://github.com/OldUnreal/UT2004Patches/releases)
- `deps/` — Pre-compiled `unshield` binaries (amd64 + arm64) for CAB extraction
- `patch_metadata.json` — Raw GitHub releases API response
- `mods/` *(--include-mods)* — ECE Bonus Pack v1.0, ChaosUT2 Evolution v3.76, Ballistic Weapons v2.1, ONS Bonus Map Pack, ONS Torlan Map Pack; Killing Floor v2.52 is attempted but always fails (ModDB blocks headless downloads)

### Mod Download Notes

- All mod downloads are **best-effort**: if a source is unreachable the script logs an error and continues — it never aborts
- Files already present and valid (magic-byte checked) are skipped
- HD texture packs are pre-extracted into `mods/textures_4k/` during download, ready for install
- Killing Floor v2.52 is ModDB-exclusive and cannot be downloaded headlessly; skip is expected

### Download Mirrors

Each ISO is downloaded from primary mirrors with fallback:

| Priority | Source |
|----------|--------|
| 1 | `files.oldunreal.net` |
| 2 | `files2.oldunreal.net` |
| 3 | `files3.oldunreal.net` |
| 4 (backup) | `archive.org` |

Files are verified after download with SHA256 checksums. If a file already exists locally and passes verification, the download is skipped.

### GitHub API Rate Limits

Unauthenticated GitHub API requests are limited to 60/hour. To avoid this, set a token:

```bash
export GITHUB_TOKEN="ghp_your_token_here"
./scripts/download_all.sh
```

Both `GITHUB_TOKEN` and `GH_TOKEN` environment variables are supported.

---

## Install Scripts

Install scripts extract and set up games entirely from local archive files. No network access is required (unless `unshield` needs to be downloaded for UT2004).

### Common Options

All install scripts share these options:

| Option | Description |
|--------|-------------|
| `-h`, `--help` | Show help |
| `--license` | Show AGPLv3 license |
| `-s`, `--source` | Path to archive directory (**required**) |
| `-d`, `--destination` | Install directory (game-specific default) |
| `--app` | Create XDG application menu entry |
| `--desktop` | Create desktop shortcut |
| `--install-mods` | Install mods from `<source>/mods/` |

**Wrong-game detection:** If you pass the wrong archive directory (e.g., `./archive/ut99` to `install_unreal.sh`), the script detects the mismatch from the ISO filename and tells you which script to use instead.

### install_unreal.sh

```bash
./scripts/install_unreal.sh -s <archive_dir> [-d <install_dir>] [--app] [--desktop]
                             [--install-mods] [--texture-quality=le|4k]
```

**Default destination:** `~/.local/share/OldUnreal/UnrealGold`

**Dependencies:** `bash`, `7z` or `7zz`, `tar`

**What it does:**
1. Verifies ISO checksum
2. Extracts ISO to staging (excludes Windows binaries, setup files, translation files)
3. Corrects file casing (ISO uses UPPERCASE, game expects ProperCase)
4. Applies the latest Linux patch
5. Cleans up localization files
6. *(--install-mods)* Installs HD texture pack at selected quality
7. Optionally creates desktop/app entries

**Texture quality option:** `--texture-quality=4k` (default: `4k`; no LE edition exists at any scriptable URL)

**Example:**

```bash
./scripts/install_unreal.sh -s ./archive/unreal_gold -d ~/Games/UnrealGold --app
./scripts/install_unreal.sh -s ./archive/unreal_gold --install-mods
```

### install_ut99.sh

```bash
./scripts/install_ut99.sh -s <archive_dir> [-d <install_dir>] [--app] [--desktop]
                           [--install-mods] [--texture-quality=le|4k]
```

**Default destination:** `~/.local/share/OldUnreal/UnrealTournament`

**Dependencies:** `bash`, `7z` or `7zz`, `tar`
**Mod dependencies:** `p7zip-plugins` (for `.rar` Nali Weapons archive)

**What it does:**
1. Verifies ISO and Bonus Pack 4 checksums
2. Extracts ISO (excludes Windows binaries, setup dirs, non-English translation files)
3. Extracts Bonus Pack 4
4. Applies the latest Linux patch (architecture-specific)
5. Decompresses `.uz` map files using `ucc-bin` (provided by the patch)
6. Applies Cybrosis map fix (`DM-Cybrosis][.unr` copied to `DOM-Cybrosis][.unr`)
7. Cleans up non-English localization files
8. *(--install-mods)* Installs Bonus Packs 1-3, HD textures, Nali Weapons 3, Monster Hunt, Rocket Arena UT, Infiltration, ChaosUT v1.1, Thievery UT v1.7.5; then re-applies patch and restores `Entry.unr`
9. Optionally creates desktop/app entries

**Texture quality option:** `--texture-quality=4k` (default: `4k`; no LE edition exists at any scriptable URL)

**Infiltration note:** Infiltration v2.9 is a total conversion mod. After installation it is accessible via:
```bash
./System64/ut-bin-amd64 -ini=Infiltration.ini
```
The base game launches normally without this flag. Both coexist in the same install.

**Thievery UT note:** Thievery UT v1.7.5 is a total conversion mod distributed as an InnoSetup `.exe`. Installation requires `innoextract` (or `7z` as a fallback). After installation it is accessible by selecting it from the UT99 main menu or running with its own ini.

**Example:**

```bash
./scripts/install_ut99.sh -s ./archive/ut99 -d ~/Games/UT99 --app --desktop
./scripts/install_ut99.sh -s ./archive/ut99 --install-mods --texture-quality=4k
```

### install_ut2004.sh

```bash
./scripts/install_ut2004.sh -s <archive_dir> [-d <install_dir>] [--app] [--desktop]
                             [--install-mods]
```

**Default destination:** `~/.local/share/OldUnreal/UT2004`

**Dependencies:** `bash`, `7z` or `7zz`, `tar`, `unshield`

**What it does:**
1. Resolves `unshield` (archive copy → system → live download)
2. Verifies ISO checksum (accepts both primary and archive.org versions)
3. Extracts ISO to staging (multi-disc structure with Disk1, Disk2, etc.)
4. Symlinks CAB/HDR files from all disc directories into a single location
5. Runs `unshield` to extract Windows installer CAB archives
6. Installs game files from extracted data (maps folder names to proper game directories)
7. Removes Windows-only binaries from extracted data
8. Applies the latest Linux patch
9. Fixes `MainMenuClass` in `UT2004.ini` (replaces `UT2K4MainMenu` with `UT2K4MainMenuWS`)
10. *(--install-mods)* Installs ECE Bonus Pack, ChaosUT2, Ballistic Weapons, Killing Floor, ONS map packs
11. Optionally creates desktop/app entries

**Mods installed (--install-mods):**

| Mod | Maps Added |
|-----|-----------|
| ECE Bonus Pack v1.0 | ONS-Adara, ONS-IslandHop, ONS-Tricky, ONS-Urban |
| ChaosUT2 Evolution v3.76 | Various DM/CTF/ONS chaos maps |
| Ballistic Weapons v2.1 | — (weapon mutator) |
| Killing Floor v2.52 | — (best-effort, usually skipped) |
| ONS Bonus Map Pack | ONS-Ascendancy, ONS-Aridoom |
| ONS Torlan Map Pack | 20 ONS-Torlan variant maps |

**Example:**

```bash
./scripts/install_ut2004.sh -s ./archive/ut2004 -d ~/Games/UT2004 --app
./scripts/install_ut2004.sh -s ./archive/ut2004 --install-mods
```

### unshield Resolution (UT2004)

The UT2004 installer needs `unshield` to extract Windows installer CAB files. It resolves the binary in this order:

1. **Archive copy** — `<source>/deps/unshield-<arch>` (downloaded by `download_ut2004.sh`)
2. **System PATH** — If `unshield` is installed as a system package
3. **Live download** — Downloads from OldUnreal's GitHub repo as a last resort

If you run `download_ut2004.sh` first, the pre-compiled binary is already archived and no system package or network access is needed at install time.

---

## Typical Workflow

### First-Time Setup (Preservation + Mods)

```bash
# 1. Download everything including mods
./scripts/download_all.sh --include-mods

# 2. Verify the archive
cat ./archive/*/SHA256SUMS

# 3. Back up the archive/ directory to external storage
rsync -av ./archive/ /mnt/backup/oldunreal-archive/
```

### Installing a Game (Base Only)

```bash
# From the archive (no network needed)
./scripts/install_ut99.sh -s ./archive/ut99 --app

# From a backup
./scripts/install_ut99.sh -s /mnt/backup/oldunreal-archive/ut99 -d ~/Games/UT99
```

### Installing a Game with Mods

```bash
# Requires --include-mods to have been run during download first
./scripts/install_ut99.sh -s ./archive/ut99 --install-mods
./scripts/install_ut2004.sh -s ./archive/ut2004 --install-mods
```

### Re-Downloading After Patch Updates

```bash
# Re-run download to pick up new patches (ISOs and already-valid mods are skipped)
./scripts/download_all.sh --include-mods
```
