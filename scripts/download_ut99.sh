#!/usr/bin/env bash
# download_ut99.sh - Download and preserve UT99 (Unreal Tournament GOTY) game assets
# SPDX-License-Identifier: AGPL-3.0-or-later
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_VERSION="1.1"

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/download.sh
source "${SCRIPT_DIR}/lib/download.sh"
# shellcheck source=lib/github_patches.sh
source "${SCRIPT_DIR}/lib/github_patches.sh"
# shellcheck source=lib/mods.sh
source "${SCRIPT_DIR}/lib/mods.sh"

# -- Constants --

ISO_FILENAME="UT_GOTY_CD1.ISO"
ISO_SIZE="649633792"
ISO_SHA256="e184984ca88f001c5ddd52035d76cd64e266e26c74975161b5ed72366c74704f"

ISO_MIRRORS=(
	"https://files.oldunreal.net/${ISO_FILENAME}"
	"https://files2.oldunreal.net/${ISO_FILENAME}"
	"https://files3.oldunreal.net/${ISO_FILENAME}"
	"https://archive.org/download/ut-goty/UT_GOTY_CD1.iso"
)

BP4_FILENAME="utbonuspack4-zip.7z"
BP4_SIZE="11268844"
BP4_SHA256="5b7a1080724a122a596c226c50d4dc7c2d7636ceaf067e9c12112014a170ffba"

BP4_MIRRORS=(
	"https://files.oldunreal.net/${BP4_FILENAME}"
	"https://files2.oldunreal.net/${BP4_FILENAME}"
	"https://files3.oldunreal.net/${BP4_FILENAME}"
)

PATCH_API_URL="https://api.github.com/repos/OldUnreal/UnrealTournamentPatches/releases/latest"

# UT99 patches are per-architecture (OldUnreal uses -Linux-amd64, -Linux-arm64, etc.)
PATCH_FILTERS=("-linux-amd64" "-linux-arm64" "-linux-x86" "-windows")

# -- Mod Constants --

# UT99 Official Bonus Packs 1-3 (Pack 4 is already downloaded as a base asset)
# Note: The GOTY ISO may already include BPs 1-3; these are downloaded as extras
# for completeness and standalone use.
# Hosted on Unreal Archive CDN (NA + EU OVH mirrors).
BP1_FILENAME="utbonuspack-zip.zip"
BP1_MIRRORS=(
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/managed/Unreal%20Tournament/patches-updates/bonus-packs/${BP1_FILENAME}"
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/managed/Unreal%20Tournament/patches-updates/bonus-packs/${BP1_FILENAME}"
)

BP2_FILENAME="utbonuspack2-zip.zip"
BP2_MIRRORS=(
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/managed/Unreal%20Tournament/patches-updates/bonus-packs/${BP2_FILENAME}"
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/managed/Unreal%20Tournament/patches-updates/bonus-packs/${BP2_FILENAME}"
)

BP3_FILENAME="utbonuspack3-zip.zip"
BP3_MIRRORS=(
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/managed/Unreal%20Tournament/patches-updates/bonus-packs/${BP3_FILENAME}"
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/managed/Unreal%20Tournament/patches-updates/bonus-packs/${BP3_FILENAME}"
)

# HD Texture pack — UT99 HD Textures v3.5.1 (4K edition, ~7.7 GB), v3.0 fallback (~2.7 GB)
# Both hosted on MediaFire via OldUnreal.com. Confirmed direct downloads (one redirect each).
# Download page: https://www.oldunreal.com/downloads/textures/
# Only 4K is available as a scriptable download; no LE edition exists at any reachable URL.
UT99_HD_4K_FILENAME="UT99-HD4K-Textures-UTX-3.5.1.zip"
UT99_HD_4K_URLS=(
	"https://www.mediafire.com/download/2e7xyhiigh9rs6z"
	"https://www.mediafire.com/file/cbwu7x996gxf8hh/UT99-HD-Texture-Pack-3.0.4.zip/file"
)

# Nali Weapons 3 (Final) — hosted on Unreal Archive CDN
NW3_FILENAME="NW3Final.rar"
NW3_MIRRORS=(
	"https://unrealarchiveusa.blob.core.windows.net/files/Unreal%20Tournament/Mutators/N/e/2/2f8503/NW3Final.rar"
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/Unreal%20Tournament/Mutators/N/e/2/2f8503/NW3Final.rar"
	"https://files.vohzd.com/unreal/unreal-tournament/mutators/NW3Final.rar"
)

# Monster Hunt v613 — GitHub releases (tag is "releases/v613") + Unreal Archive CDN
MH_FILENAME="MonsterHunt613.zip"
MH_MIRRORS=(
	"https://github.com/shrimpza/monsterhunt/releases/download/releases/v613/MonsterHunt613.zip"
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/gametypes/Unreal%20Tournament/monster-hunt/MonsterHunt613.zip"
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/gametypes/Unreal%20Tournament/monster-hunt/MonsterHunt613.zip"
)

# Rocket Arena UT 1.60 — Unreal Archive CDN
RAUT_FILENAME="RocketArenaUT160_Raw.zip"
RAUT_MIRRORS=(
	"https://unrealarchiveusa.blob.core.windows.net/files/gametypes/Unreal%20Tournament/rocket-arena-ut/${RAUT_FILENAME}"
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/gametypes/Unreal%20Tournament/rocket-arena-ut/${RAUT_FILENAME}"
)

# Infiltration v2.9 Full — Unreal Archive CDN
INF_FILENAME="INF29man_full.zip"
INF_MIRRORS=(
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/gametypes/Unreal%20Tournament/infiltration/INF29man_full.zip"
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/gametypes/Unreal%20Tournament/infiltration/INF29man_full.zip"
)

# ChaosUT v1.1 Full (non-UMOD) — Unreal Archive CDN
# Download page: https://unrealarchive.org/unreal-tournament/mods/chaos-ut/
CHAOSUT_FILENAME="chaosut_v1-1_full_nonumod.zip"
CHAOSUT_MIRRORS=(
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/gametypes/Unreal%20Tournament/chaosut/chaosut_v1-1_full_nonumod.zip"
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/gametypes/Unreal%20Tournament/chaosut/chaosut_v1-1_full_nonumod.zip"
)

# Thievery UT v1.7.5 (InnoSetup .exe) — Unreal Archive CDN
# Asymmetric multiplayer stealth mod (guards vs thieves). Requires innoextract to install.
# Download page: https://unrealarchive.org/unreal-tournament/mods/thievery/
THIEVERY_FILENAME="ThieveryUT_-_1.7.5.exe"
THIEVERY_MIRRORS=(
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/gametypes/Unreal%20Tournament/thieveryut/ThieveryUT_-_1.7.5.exe"
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/gametypes/Unreal%20Tournament/thieveryut/ThieveryUT_-_1.7.5.exe"
)

# -- Usage --

print_help () {
	cat <<EOF
download_ut99.sh v${SCRIPT_VERSION} - Download UT99 (Unreal Tournament GOTY) assets for preservation

Usage: ${0##*/} [-h|--help] [--license] [-o|--output-dir <path>] [--include-mods]

Options:
    -h, --help          Show this help message
    --license           Show license (AGPLv3)
    -o, --output-dir    Output directory (default: ./archive/ut99)
    --include-mods      Also download mods and HD texture packs into <output-dir>/mods/

Examples:
    ${0##*/}                        # Download to ./archive/ut99
    ${0##*/} -o /mnt/backup/ut99    # Download to custom location
    ${0##*/} --include-mods         # Download game assets + mods

Mods downloaded (--include-mods):
    Official Bonus Packs 1-3        Unreal Archive CDN
    HD Textures 4K v3.5 (~7.7 GB)  OldUnreal.com via MediaFire (v3.0 fallback)
    Nali Weapons 3 (Final, 78 MB)   Unreal Archive CDN
    Monster Hunt v613 (9 MB)        GitHub / Unreal Archive CDN
    Rocket Arena UT 1.60 (20 MB)    Unreal Archive CDN
    Infiltration 2.9 (405 MB)       Unreal Archive CDN
    ChaosUT v1.1 (34 MB)            Unreal Archive CDN
    Thievery UT v1.7.5 (203 MB)     Unreal Archive CDN (innoextract needed to install)

Notes:
    Only the 4K edition of HD textures is available as a scriptable download.
    If download fails, get it manually from:
      https://www.oldunreal.com/downloads/textures/
    Place extracted .utx files in: <output-dir>/mods/textures_4k/

Environment:
    GITHUB_TOKEN / GH_TOKEN    GitHub API token for authenticated requests
EOF
}

# -- Mod Download --

# download_ut99_mods <mods_dir>
# Downloads all UT99 mods and texture packs into mods_dir. Non-fatal on failures.
download_ut99_mods () {
	local mods_dir="${1}"

	ensure_dir "${mods_dir}"

	# Official Bonus Packs 1-3
	log_info "Mods: Downloading Official Bonus Pack 1"
	download_mod_best_effort "UT99 Bonus Pack 1" \
		"${mods_dir}/${BP1_FILENAME}" \
		"${BP1_MIRRORS[@]}"
	echo ""

	log_info "Mods: Downloading Official Bonus Pack 2"
	download_mod_best_effort "UT99 Bonus Pack 2" \
		"${mods_dir}/${BP2_FILENAME}" \
		"${BP2_MIRRORS[@]}"
	echo ""

	log_info "Mods: Downloading Official Bonus Pack 3"
	download_mod_best_effort "UT99 Bonus Pack 3" \
		"${mods_dir}/${BP3_FILENAME}" \
		"${BP3_MIRRORS[@]}"
	echo ""

	# HD Textures 4K (only edition available as a scriptable download)
	log_info "Mods: Downloading HD Textures 4K v3.5"
	local textures_4k_dir="${mods_dir}/textures_4k"
	ensure_dir "${textures_4k_dir}"
	download_mod_best_effort "UT99 HD Textures 4K v3.5" \
		"${mods_dir}/${UT99_HD_4K_FILENAME}" \
		"${UT99_HD_4K_URLS[@]}"
	echo ""

	# Pre-extract 4K pack into textures_4k/
	local archive="${mods_dir}/${UT99_HD_4K_FILENAME}"
	if [[ -f "${archive}" ]] && [[ -s "${archive}" ]]
	then
		if ! find "${textures_4k_dir}" -name "*.utx" -print -quit 2>/dev/null | grep -q .
		then
			log_step "Extracting ${UT99_HD_4K_FILENAME} into textures_4k/"
			if extract_mod_archive "${archive}" "${textures_4k_dir}"
			then
				log_success "Extracted: ${UT99_HD_4K_FILENAME}"
			else
				log_error "Failed to extract ${UT99_HD_4K_FILENAME} — textures may not install"
			fi
		else
			log_success "Already extracted: ${UT99_HD_4K_FILENAME}"
		fi
	fi
	echo ""

	# Nali Weapons 3
	log_info "Mods: Downloading Nali Weapons 3"
	download_mod_best_effort "Nali Weapons 3 Final" \
		"${mods_dir}/${NW3_FILENAME}" \
		"${NW3_MIRRORS[@]}"
	echo ""

	# Monster Hunt
	log_info "Mods: Downloading Monster Hunt v613"
	download_mod_best_effort "Monster Hunt v613" \
		"${mods_dir}/${MH_FILENAME}" \
		"${MH_MIRRORS[@]}"
	echo ""

	# Rocket Arena UT
	log_info "Mods: Downloading Rocket Arena UT 1.60"
	download_mod_best_effort "Rocket Arena UT 1.60" \
		"${mods_dir}/${RAUT_FILENAME}" \
		"${RAUT_MIRRORS[@]}"
	echo ""

	# Infiltration
	log_info "Mods: Downloading Infiltration v2.9"
	download_mod_best_effort "Infiltration v2.9 Full" \
		"${mods_dir}/${INF_FILENAME}" \
		"${INF_MIRRORS[@]}"
	echo ""

	# ChaosUT v1.1
	log_info "Mods: Downloading ChaosUT v1.1"
	download_mod_best_effort "ChaosUT v1.1" \
		"${mods_dir}/${CHAOSUT_FILENAME}" \
		"${CHAOSUT_MIRRORS[@]}"
	echo ""

	# Thievery UT v1.7.5
	log_info "Mods: Downloading Thievery UT v1.7.5"
	download_mod_best_effort "Thievery UT v1.7.5" \
		"${mods_dir}/${THIEVERY_FILENAME}" \
		"${THIEVERY_MIRRORS[@]}"
	echo ""
}

# -- Main --

main () {
	local output_dir="${SCRIPT_DIR}/../archive/ut99"
	local include_mods="off"

	while [[ $# -gt 0 ]]
	do
		case "${1}" in
			-h|--help)
				print_help
				exit 0
				;;
			--license)
				print_license
				exit 0
				;;
			-o|--output-dir)
				[[ $# -lt 2 ]] && log_fatal "Missing value for ${1}"
				output_dir="${2}"
				shift
				;;
			--include-mods)
				include_mods="on"
				;;
			*)
				log_fatal "Unknown argument: ${1}. Use -h for help."
				;;
		esac
		shift
	done

	ensure_dir "${output_dir}"
	output_dir="$(cd "${output_dir}" >/dev/null && pwd)"

	local patches_dir="${output_dir}/patches"
	ensure_dir "${patches_dir}"

	log_info "=== UT99 (Unreal Tournament GOTY) Asset Downloader ==="
	log_info "Output: ${output_dir}"
	echo ""

	# Check dependencies
	check_dep_any curl wget wget2 >/dev/null
	check_dep_any jq yq >/dev/null

	# Step 1: Download ISO
	log_info "Step 1: Download game ISO"
	download_with_mirrors \
		"${output_dir}/${ISO_FILENAME}" \
		"${ISO_SHA256}" \
		"${ISO_SIZE}" \
		"${ISO_MIRRORS[@]}"
	echo ""

	# Step 2: Download Bonus Pack 4
	log_info "Step 2: Download Bonus Pack 4"
	download_with_mirrors \
		"${output_dir}/${BP4_FILENAME}" \
		"${BP4_SHA256}" \
		"${BP4_SIZE}" \
		"${BP4_MIRRORS[@]}"
	echo ""

	# Step 3: Fetch patch metadata
	log_info "Step 3: Fetch patch metadata from GitHub"
	local metadata_file="${output_dir}/patch_metadata.json"
	fetch_releases_json "${PATCH_API_URL}" "${metadata_file}"
	echo ""

	# Step 4: Download all patch variants (all architectures)
	log_info "Step 4: Download patches (all architectures)"
	download_all_patches "${metadata_file}" "${patches_dir}" "${PATCH_FILTERS[@]}"
	echo ""

	# Step 5 (optional): Download mods
	if [[ "${include_mods}" == "on" ]]
	then
		log_info "Step 5: Download mods"
		download_ut99_mods "${output_dir}/mods"
		log_info "Step 6: Generate SHA256SUMS"
	else
		log_info "Step 5: Generate SHA256SUMS"
	fi
	generate_checksums "${output_dir}"
	echo ""

	log_info "=== UT99 assets preserved successfully ==="
}

main "$@"
