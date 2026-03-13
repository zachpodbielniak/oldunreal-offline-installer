# Maintenance Guide

## Routine Tasks

### Updating Patches

OldUnreal releases new patches periodically. To update your archive:

```bash
# Re-run the download scripts — ISOs are skipped (checksum match), patches are re-fetched
./scripts/download_all.sh
```

The download scripts always fetch the latest `patch_metadata.json` from GitHub. New patch files are downloaded; existing ones with matching sizes are skipped. The `SHA256SUMS` manifest is regenerated.

**Note:** Old patch versions are not deleted. If you want to clean up old patches, manually remove them from `archive/<game>/patches/` before re-running.

### Verifying Archive Integrity

Each game directory contains a `SHA256SUMS` file generated at download time:

```bash
cd archive/unreal_gold && sha256sum -c SHA256SUMS
cd archive/ut99 && sha256sum -c SHA256SUMS
cd archive/ut2004 && sha256sum -c SHA256SUMS
```

### Backing Up

The `archive/` directory is self-contained. Copy it anywhere:

```bash
rsync -av archive/ /mnt/nas/oldunreal-archive/
```

---

## Troubleshooting

### "No Linux patch found"

The install script couldn't find a patch matching your architecture in the `patches/` directory.

**Check what's there:**
```bash
ls -la archive/<game>/patches/
```

**Common causes:**
- Download script was run before filter fixes — re-run `download_<game>.sh`
- Architecture mismatch — OldUnreal uses `amd64`/`arm64` naming, not `x86_64`/`aarch64`. The install scripts handle both, but verify the filenames match

### "Failed to open data1.cab" (UT2004)

The `unshield` binary can't read the CAB file. Common causes:

- **Relative path issue:** The install script should resolve all paths to absolute. If you see paths with newlines, check for `CDPATH` interference (all `cd` calls in the scripts use `>/dev/null` to suppress `CDPATH` output)
- **Broken symlinks:** The CAB extraction creates symlinks from `Disk*/` directories. If the staging directory was partially cleaned up, the symlinks may be dangling. Remove `<dest>/.staging/` and re-run
- **Wrong unshield version:** The pre-compiled binary may not work on your distro. Install `unshield` from your package manager instead:
  - Fedora: `sudo dnf install unshield`
  - Debian/Ubuntu: `sudo apt install unshield`
  - Arch: `sudo pacman -S unshield`

### "All mirrors failed"

All download sources are unreachable. Possible actions:

- Check your network connection
- Try setting `GITHUB_TOKEN` for GitHub rate limit issues
- Check if the mirrors are actually down: `curl -I https://files.oldunreal.net/`
- If mirrors are permanently gone, that's exactly why this archive exists — use your local copy

### GitHub API rate limit (403)

Unauthenticated requests: 60/hour. Set a token:

```bash
export GITHUB_TOKEN="ghp_..."
# or
export GH_TOKEN="ghp_..."
```

Create a token at https://github.com/settings/tokens (no special scopes needed for public repos).

### "Can't find file 'Index.unr'" when starting a new game (Unreal Gold)

The 227k patch ships `DefaultLinux.ini` with `Map=Index.unr` in the `[URL]` section, but `Index.unr` is not included in the patch or the ISO. The original value was `Map=Entry.unr`.

The patch installs `DefaultLinux.ini` into **both** `System/` and `System64/` (and `SystemARM64/`). The game binary reads config from its own directory, so both must be fixed — fixing only `System/` is not enough.

**Quick fix (existing install):**
```bash
INSTALL=~/.local/share/OldUnreal/UnrealGold
for f in \
    "${INSTALL}/System/DefaultLinux.ini" \
    "${INSTALL}/System/Default.ini" \
    "${INSTALL}/System64/DefaultLinux.ini" \
    "${INSTALL}/SystemARM64/DefaultLinux.ini"
do
    [[ -f "$f" ]] && sed -i 's/^Map=Index\.unr\r\?$/Map=Entry.unr/' "$f"
done
```

**Note:** `Unreal.ini` (the runtime config) is generated from `DefaultLinux.ini` on first launch. If `Unreal.ini` already exists in `System64/`, patch it too:
```bash
sed -i 's/^Map=Index\.unr\r\?$/Map=Entry.unr/' \
    ~/.local/share/OldUnreal/UnrealGold/System64/Unreal.ini 2>/dev/null || true
```

The `\r\?` handles the Windows CRLF line endings in `Default.ini` (from the ISO). The install script applies this fix automatically for fresh installs.

### "Missing Engine.int" / menus disappear after resolution change (Unreal Gold)

UE1 requires `.int` locale files in `System/`. The OldUnreal 227 patch places them in `SystemLocalized/int/` rather than `System/`, and the ISO provides them in `SYSTEM/`. If they end up only in `SystemLocalized/int/` the game crashes on startup with a missing resource error; if the resolution dialog writes new config values before the locale is found, the menu may also fail to render on next launch.

**Quick fix (existing install):**
```bash
cp ~/.local/share/OldUnreal/UnrealGold/SystemLocalized/int/*.int \
   ~/.local/share/OldUnreal/UnrealGold/System/
```

**Permanent fix:** Re-run the installer (the script now correctly includes `SYSTEM/*.int` from the ISO and no longer deletes `.int` files during localization cleanup):
```bash
./scripts/install_unreal.sh -s ./archive/unreal_gold
```

### 7z version compatibility

The scripts detect the 7z version and use the appropriate symlink flag:
- 7z < 25.1: `-snl`
- 7z >= 25.1: `-snld`

If you get extraction errors related to symlinks, check your 7z version: `7z 2>&1 | head -2`

### "Can't find Package in file Package Credits.Base" (UT99)

Infiltration v2.9 overwrote `Maps/Entry.unr` with its TC-specific version, which requires `Credits.u` — a package not available in the archive.

**Fix:** Re-run the installer. The install script backs up `Entry.unr` before installing mods and restores it afterward.

```bash
./scripts/install_ut99.sh -s ./archive/ut99 -d ./install/ut99 --install-mods
```

If you want to run Infiltration specifically, launch it with:
```bash
./install/ut99/System64/ut-bin-amd64 -ini=Infiltration.ini
```

### "Can't find Function UWindow.UWindowTextAreaControl.MouseWheelUp" (UT99)

Infiltration ships a 2002-era `UWindow.u` that pre-dates mouse wheel support added by OldUnreal's patch. The old file overwrote the correct one.

**Fix:** Re-run the installer. The install script re-applies the Linux patch after all mods to restore `UWindow.u` and `UMenu.u`.

### Thievery UT v1.7.5 requires innoextract (UT99)

Thievery UT is distributed as an InnoSetup `.exe`. The install script uses `innoextract` to extract it; if unavailable it falls back to `7z`.

```bash
# Fedora
dnf install innoextract
```

If neither tool can extract the `.exe`, the mod is skipped with an error. All other mods still install normally.


### Mod files installed to wrong directory (UT99/UT2004)

Some mod archives use lowercase directory names (`system/`, `textures/`, `sound/`) or non-standard names (`static mesh/`). On Linux these are distinct from the game's PascalCase dirs (`System/`, `Textures/`, `Sounds/`).

The install scripts include a post-mod normalization step that merges all known lowercase/variant dir names into their correct counterparts. If you've installed manually or with an older version of the scripts, fix it by re-running the installer.

### Killing Floor v2.52 not installed (UT2004)

This is expected. Killing Floor v2.52 is only available on ModDB, which blocks headless/direct downloads. The script attempts the download, logs a graceful error, and continues. All other mods install successfully.

If you want Killing Floor, download it manually from ModDB and place the zip as:
```
archive/ut2004/mods/KillingFloor252.zip
```
Then re-run the install script.

### ChaosUT2 textures not found in game (UT2004)

ChaosUT2's zip has a mixed structure: a `System/` dir at the root alongside a `ChaosUT2/` wrapper dir. Older versions of the install script didn't unwrap `ChaosUT2/`, leaving textures at `ChaosUT2/Textures/` instead of `Textures/`.

**Fix:** Re-run the installer (the unwrap logic now handles all non-game-dir top-level entries).

---

## Updating Source URLs

If OldUnreal moves their files to new mirrors, update the constants at the top of each download script:

### ISO Mirrors

In `download_unreal.sh`, `download_ut99.sh`, `download_ut2004.sh`:

```bash
ISO_MIRRORS=(
    "https://new-mirror.example.com/FILENAME.ISO"
    # ... more mirrors
)
```

Keep the SHA256 and size constants unchanged unless the actual ISO file changes (which is unlikely).

### GitHub Patch Repositories

If OldUnreal moves their patch repos:

```bash
PATCH_API_URL="https://api.github.com/repos/NEW_ORG/NEW_REPO/releases"
```

### Patch Download Filters

The download scripts use substring filters to match patch assets from GitHub releases. If OldUnreal changes their naming convention:

In `download_ut99.sh`:
```bash
PATCH_FILTERS=("-linux-amd64" "-linux-arm64" "-linux-x86" "-windows")
```

In `download_unreal.sh`:
```bash
PATCH_FILTERS=("-linux" "-windows.zip")
```

In `download_ut2004.sh`:
```bash
PATCH_FILTERS=("-linux" "-windows")
```

These are case-insensitive substring matches against the asset's `browser_download_url`.

### unshield Binary URL

In `download_ut2004.sh`:
```bash
UNSHIELD_BASE_URL="https://raw.githubusercontent.com/OldUnreal/FullGameInstallers/master/Linux/deps"
```

And the fallback in `install_ut2004.sh` (`resolve_unshield` function) has the same URL hardcoded.

### Mod URLs

Mod URLs are defined as `*_MIRRORS` arrays at the top of each download script. If a CDN moves:

- **Unreal Archive CDN** uses Azure blob storage (`unrealarchiveusa.blob.core.windows.net`, `unrealarchivesgp.blob.core.windows.net`) and OVH S3 (`unreal-archive-files-eu.s3.de.io.cloud.ovh.net`, `unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net`). Both are mirrored so either can be removed if it goes down.
- **MediaFire** HD texture URLs use `/download/<key>` format (one redirect, then direct download). If a link dies, find the new file on [OldUnreal.com downloads](https://www.oldunreal.com/downloads/textures/).

---

## Adding a New Game

If OldUnreal releases another game installer, create new scripts following the existing pattern:

1. **Analyze the installer** — Read the entrypoint in the OldUnreal `FullGameInstallers` repo to find URLs, checksums, sizes, ignore patterns, and installation steps
2. **Create download script** — Copy `download_unreal.sh` as a template, update constants
3. **Create install script** — Copy the closest existing install script as a template, implement the game-specific extraction and fix steps
4. **Update `download_all.sh`** — Add the new game to the wrapper
5. **Update docs** — Add the game to the README table and usage guide

---

## Dependencies by Distro

### Fedora

```bash
# Base (required)
sudo dnf install p7zip curl jq unshield

# Mod extras (optional)
sudo dnf install p7zip-plugins   # for .rar archives (Nali Weapons 3)
sudo dnf install innoextract     # for InnoSetup .exe mods (not currently needed)
```

### Debian / Ubuntu

```bash
# Base (required)
sudo apt install p7zip-full curl jq unshield

# Mod extras (optional)
sudo apt install p7zip-rar        # for .rar archives
sudo apt install innoextract      # for InnoSetup .exe mods
```

### Arch Linux

```bash
# Base (required)
sudo pacman -S p7zip curl jq unshield

# Mod extras (optional)
sudo pacman -S p7zip              # includes RAR support
sudo pacman -S innoextract
```

### openSUSE

```bash
# Base (required)
sudo zypper install p7zip-full curl jq unshield
```

`unshield` is only required for UT2004. If you ran `download_ut2004.sh`, the pre-compiled binary in `archive/ut2004/deps/` is used automatically.

`p7zip-plugins` / `p7zip-rar` is only needed if installing UT99 mods that include `.rar` archives (currently Nali Weapons 3).
