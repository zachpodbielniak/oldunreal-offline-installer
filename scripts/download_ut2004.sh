#!/usr/bin/env bash
# download_ut2004.sh - Download and preserve UT2004 game assets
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

# Primary mirrors have one version, archive.org has a different (larger) version
# Both are valid ISOs, so we accept either checksum
ISO_FILENAME="UT2004.ISO"

ISO_PRIMARY_SIZE="2995322880"
ISO_PRIMARY_SHA256="43e9182ae20bcbc0f6f4588fee6c1b336c261f1465403118a1973b09b1a22541"

ISO_BACKUP_SIZE="3751510016"
ISO_BACKUP_SHA256="7ae95242aa23d5e31b353811e1e920a4377fa53cf728b8edcb17006b7f3c4e97"

ISO_PRIMARY_MIRRORS=(
	"https://files.oldunreal.net/${ISO_FILENAME}"
	"https://files2.oldunreal.net/${ISO_FILENAME}"
	"https://files3.oldunreal.net/${ISO_FILENAME}"
)

ISO_BACKUP_MIRRORS=(
	"https://archive.org/download/ut-2004/${ISO_FILENAME}"
)

PATCH_API_URL="https://api.github.com/repos/OldUnreal/UT2004Patches/releases"

# Download all patch variants
PATCH_FILTERS=("-linux" "-windows")

# Pre-compiled unshield binaries from OldUnreal repo (needed for CAB extraction)
UNSHIELD_BASE_URL="https://raw.githubusercontent.com/OldUnreal/FullGameInstallers/master/Linux/deps"
UNSHIELD_ARCHS=("amd64" "arm64")

# -- Mod Constants --

# ECE (Editor's Choice Edition) Bonus Pack v1.0
# Adds: 6 new characters, 3 vehicles (Paladin, Cicada, SPMA), 4 Onslaught maps.
# Distributed as a Linux-native tar.bz2 from Unreal Archive CDN (73.5 MB).
# No special install dependency needed (plain tar extraction).
ECE_FILENAME="ut2004-ECEBonusPack.tar.bz2"
ECE_MIRRORS=(
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/managed/Unreal%20Tournament%202004/patches-updates/bonus-packs/${ECE_FILENAME}"
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/managed/Unreal%20Tournament%202004/patches-updates/bonus-packs/${ECE_FILENAME}"
)

# ChaosUT2: Evolution v3.76 — official chaoticdreams.org
CHAOSUT2_FILENAME="cut_376_full_zip.zip"
CHAOSUT2_MIRRORS=(
	"http://files.chaoticdreams.org/Chaos/ChaosUT2_2004/cut_376_full_zip.zip"
)

# Ballistic Weapons v2.1 — Unreal Archive CDN (v2.5 is ModDB-only with no scriptable URL)
BW_FILENAME="BallisticV21_ZIP.zip"
BW_MIRRORS=(
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/Unreal%20Tournament%202004/Mutators/B/d/5/610f8c/${BW_FILENAME}"
	"https://unreal-archive-files-na.s3.ca-east-tor.io.cloud.ovh.net/Unreal%20Tournament%202004/Mutators/B/d/5/610f8c/${BW_FILENAME}"
)

# Killing Floor v2.52 — ModDB / Unreal Archive (best-effort)
KF_FILENAME="KillingFloor252.zip"
KF_MIRRORS=(
	"https://www.moddb.com/downloads/mirror/121700/96/0"
	"https://www.moddb.com/mods/killing-floor/downloads/killing-floor-252-zip-archive"
)

# ONS Bonus Map Pack (official, 10.5 MB) — Unreal Archive CDN
ONS_BP_FILENAME="UT2004-ONSBonusMapPack.zip"
ONS_BP_MIRRORS=(
	"https://unrealarchiveusa.blob.core.windows.net/files/Unreal%20Tournament%202004/MapPacks/U/8/2/890295/UT2004-ONSBonusMapPack.zip"
	"https://unrealarchivesgp.blob.core.windows.net/files/Unreal%20Tournament%202004/MapPacks/U/8/2/890295/UT2004-ONSBonusMapPack.zip"
	"https://files.vohzd.com/unreal/unreal-tournament-2004/map-packs/onslaught/UT2004-ONSBonusMapPack.zip"
)

# ONS Torlan Map Pack (20 maps, 63 MB) — Unreal Archive CDN
ONS_TORLAN_FILENAME="onstorlanmappack.zip"
ONS_TORLAN_MIRRORS=(
	"https://unrealarchiveusa.blob.core.windows.net/files/Unreal%20Tournament%202004/MapPacks/O/0/3/d4ba08/onstorlanmappack.zip"
	"https://unreal-archive-files-eu.s3.de.io.cloud.ovh.net/Unreal%20Tournament%202004/MapPacks/O/0/3/d4ba08/onstorlanmappack.zip"
	"https://files.vohzd.com/unreal/unreal-tournament-2004/map-packs/onslaught/onstorlanmappack.zip"
)

# -- Usage --

print_help () {
	cat <<EOF
download_ut2004.sh v${SCRIPT_VERSION} - Download UT2004 assets for preservation

Usage: ${0##*/} [-h|--help] [--license] [-o|--output-dir <path>] [--include-mods]

Options:
    -h, --help          Show this help message
    --license           Show license (AGPLv3)
    -o, --output-dir    Output directory (default: ./archive/ut2004)
    --include-mods      Also download mods and content packs into <output-dir>/mods/

Examples:
    ${0##*/}                          # Download to ./archive/ut2004
    ${0##*/} -o /mnt/backup/ut2004    # Download to custom location
    ${0##*/} --include-mods           # Download game assets + mods

Mods downloaded (--include-mods):
    ECE Bonus Pack v1.0 (73.5 MB)   Unreal Archive CDN (reliable)
    ChaosUT2 Evolution v3.76 (312 MB) chaoticdreams.org
    Ballistic Weapons v2.1 (14 MB)   Unreal Archive CDN
    Killing Floor v2.52 (294 MB)     ModDB (best-effort, may fail)
    ONS Bonus Map Pack (10.5 MB)     Unreal Archive CDN
    ONS Torlan Map Pack (63 MB)      Unreal Archive CDN

Notes:
    No HD texture packs exist for UT2004.
    Killing Floor v2.52 is ModDB-only; direct downloads are blocked and will
    fail gracefully with a logged error.
    The primary mirrors and archive.org have different ISO versions (different
    sizes and checksums). Both are valid. The script tries primary mirrors first.

Environment:
    GITHUB_TOKEN / GH_TOKEN    GitHub API token for authenticated requests
EOF
}

# -- Mod Download --

# download_ut2004_mods <mods_dir>
# Downloads all UT2004 mods and content packs into mods_dir. Non-fatal on failures.
download_ut2004_mods () {
	local mods_dir="${1}"

	ensure_dir "${mods_dir}"

	# ECE Bonus Pack
	log_info "Mods: Downloading ECE Bonus Pack v1.0"
	download_mod_best_effort "ECE Bonus Pack v1.0" \
		"${mods_dir}/${ECE_FILENAME}" \
		"${ECE_MIRRORS[@]}"
	echo ""

	# ChaosUT2: Evolution
	log_info "Mods: Downloading ChaosUT2 Evolution v3.76"
	download_mod_best_effort "ChaosUT2 Evolution v3.76" \
		"${mods_dir}/${CHAOSUT2_FILENAME}" \
		"${CHAOSUT2_MIRRORS[@]}"
	echo ""

	# Ballistic Weapons
	log_info "Mods: Downloading Ballistic Weapons v2.5"
	download_mod_best_effort "Ballistic Weapons v2.5" \
		"${mods_dir}/${BW_FILENAME}" \
		"${BW_MIRRORS[@]}"
	echo ""

	# Killing Floor
	log_info "Mods: Downloading Killing Floor v2.52"
	download_mod_best_effort "Killing Floor v2.52" \
		"${mods_dir}/${KF_FILENAME}" \
		"${KF_MIRRORS[@]}"
	echo ""

	# ONS Bonus Map Pack
	log_info "Mods: Downloading ONS Bonus Map Pack"
	download_mod_best_effort "ONS Bonus Map Pack" \
		"${mods_dir}/${ONS_BP_FILENAME}" \
		"${ONS_BP_MIRRORS[@]}"
	echo ""

	# ONS Torlan Map Pack
	log_info "Mods: Downloading ONS Torlan Map Pack"
	download_mod_best_effort "ONS Torlan Map Pack" \
		"${mods_dir}/${ONS_TORLAN_FILENAME}" \
		"${ONS_TORLAN_MIRRORS[@]}"
	echo ""
}

# -- Main --

main () {
	local output_dir="${SCRIPT_DIR}/../archive/ut2004"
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

	log_info "=== UT2004 Asset Downloader ==="
	log_info "Output: ${output_dir}"
	echo ""

	# Check dependencies
	check_dep_any curl wget wget2 >/dev/null
	check_dep_any jq yq >/dev/null

	# Step 1: Download ISO
	# Try primary mirrors first (smaller ISO), fall back to archive.org (larger ISO)
	log_info "Step 1: Download game ISO"

	local iso_path="${output_dir}/${ISO_FILENAME}"
	local both_sha256="${ISO_PRIMARY_SHA256};;${ISO_BACKUP_SHA256}"
	local both_sizes="${ISO_PRIMARY_SIZE};;${ISO_BACKUP_SIZE}"

	# Check if we already have a valid file (either version)
	if file_already_valid "${iso_path}" "${both_sha256}" "${both_sizes}"
	then
		: # Already logged by file_already_valid
	else
		# Try primary mirrors first
		local primary_ok=0
		local url
		for url in "${ISO_PRIMARY_MIRRORS[@]}"
		do
			log_step "Trying mirror: ${url}"
			if download_file "${url}" "${iso_path}"
			then
				if verify_file "${iso_path}" "${ISO_PRIMARY_SHA256}" "${ISO_PRIMARY_SIZE}"
				then
					log_success "Download verified: ${ISO_FILENAME} (primary)"
					primary_ok=1
					break
				fi
				log_error "Checksum mismatch, trying next mirror"
				rm -f "${iso_path}"
			fi
		done

		# Fall back to archive.org
		if [[ "${primary_ok}" -eq 0 ]]
		then
			for url in "${ISO_BACKUP_MIRRORS[@]}"
			do
				log_step "Trying backup mirror: ${url}"
				if download_file "${url}" "${iso_path}"
				then
					if verify_file "${iso_path}" "${ISO_BACKUP_SHA256}" "${ISO_BACKUP_SIZE}"
					then
						log_success "Download verified: ${ISO_FILENAME} (archive.org)"
						primary_ok=1
						break
					fi
					log_error "Checksum mismatch from backup"
					rm -f "${iso_path}"
				fi
			done
		fi

		if [[ "${primary_ok}" -eq 0 ]]
		then
			log_fatal "All mirrors failed for ${ISO_FILENAME}"
		fi
	fi
	echo ""

	# Step 2: Fetch patch metadata
	log_info "Step 2: Fetch patch metadata from GitHub"
	local metadata_file="${output_dir}/patch_metadata.json"
	fetch_releases_json "${PATCH_API_URL}" "${metadata_file}"
	echo ""

	# Step 3: Download all patch variants
	log_info "Step 3: Download patches (all architectures)"
	download_all_patches "${metadata_file}" "${patches_dir}" "${PATCH_FILTERS[@]}"
	echo ""

	# Step 4: Download pre-compiled unshield binaries
	log_info "Step 4: Download unshield binaries (for CAB extraction)"
	local deps_dir="${output_dir}/deps"
	ensure_dir "${deps_dir}"

	local arch
	for arch in "${UNSHIELD_ARCHS[@]}"
	do
		local unshield_path="${deps_dir}/unshield-${arch}"
		local unshield_url="${UNSHIELD_BASE_URL}/unshield-${arch}"

		if [[ -f "${unshield_path}" ]]
		then
			log_success "Already exists: unshield-${arch}"
		else
			download_file "${unshield_url}" "${unshield_path}" || \
				log_error "Failed to download unshield-${arch} (non-fatal)"
		fi
	done
	echo ""

	# Step 5 (optional): Download mods
	if [[ "${include_mods}" == "on" ]]
	then
		log_info "Step 5: Download mods"
		download_ut2004_mods "${output_dir}/mods"
		log_info "Step 6: Generate SHA256SUMS"
	else
		log_info "Step 5: Generate SHA256SUMS"
	fi
	generate_checksums "${output_dir}"
	echo ""

	log_info "=== UT2004 assets preserved successfully ==="
}

main "$@"
