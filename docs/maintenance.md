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

### 7z version compatibility

The scripts detect the 7z version and use the appropriate symlink flag:
- 7z < 25.1: `-snl`
- 7z >= 25.1: `-snld`

If you get extraction errors related to symlinks, check your 7z version: `7z 2>&1 | head -2`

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

## Adding a New Game

If OldUnreal releases another game installer, create new scripts following the existing pattern:

1. **Analyze the installer** — Read the entrypoint in the OldUnreal `FullGameInstallers` repo to find URLs, checksums, sizes, ignore patterns, and installation steps
2. **Create download script** — Copy `download_unreal.sh` as a template, update constants
3. **Create install script** — Copy the closest existing install script as a template, implement the game-specific extraction and fix steps
4. **Update `download_all.sh`** — Add the new game to the wrapper
5. **Update docs** — Add the game to the README table and usage guide

## Dependencies by Distro

### Fedora

```bash
sudo dnf install p7zip curl jq unshield
```

### Debian / Ubuntu

```bash
sudo apt install p7zip-full curl jq unshield
```

### Arch Linux

```bash
sudo pacman -S p7zip curl jq unshield
```

### openSUSE

```bash
sudo zypper install p7zip-full curl jq unshield
```

`unshield` is only required for UT2004. If you ran `download_ut2004.sh`, the pre-compiled binary in `archive/ut2004/deps/` is used automatically.
