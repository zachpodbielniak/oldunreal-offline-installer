#!/usr/bin/env bash
# download_unreal.sh - Download and preserve Unreal Gold game assets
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

ISO_FILENAME="UNREAL_GOLD.ISO"
ISO_SIZE="676734976"
ISO_SHA256="7e360d0cc9e5533f38859819fd3cbfea7c475ecd428f9f433b5f8e1d5742cbca"

ISO_MIRRORS=(
	"https://files.oldunreal.net/${ISO_FILENAME}"
	"https://files2.oldunreal.net/${ISO_FILENAME}"
	"https://files3.oldunreal.net/${ISO_FILENAME}"
	"https://archive.org/download/totallyunreal/${ISO_FILENAME}"
)

PATCH_API_URL="https://api.github.com/repos/OldUnreal/Unreal-testing/releases"
PATCH_FILTERS=("-linux" "-windows.zip")

# HD texture pack URLs — Unreal HD Textures v3.5 (4K edition, ~5 GB), v3.0 fallback (~2.4 GB)
# Both hosted on MediaFire via OldUnreal.com. Confirmed direct downloads (one redirect each).
# Download page: https://www.oldunreal.com/downloads/textures/
# Only 4K is available as a scriptable download; no LE edition exists at any reachable URL.
UNREAL_HD_4K_FILENAME="Unreal-HD4K-Textures-UTX-3.5.zip"
UNREAL_HD_4K_URLS=(
	"https://www.mediafire.com/download/bud4upfbs2dvvqb"
	"https://www.mediafire.com/file/xx6w1afusdwi2lf/Unreal227-HD-Texture-Pack-3.0.4.zip/file"
)

# -- Usage --

print_help () {
	cat <<EOF
download_unreal.sh v${SCRIPT_VERSION} - Download Unreal Gold assets for preservation

Usage: ${0##*/} [-h|--help] [--license] [-o|--output-dir <path>] [--include-mods]

Options:
    -h, --help          Show this help message
    --license           Show license (AGPLv3)
    -o, --output-dir    Output directory (default: ./archive/unreal_gold)
    --include-mods      Also download HD texture packs into <output-dir>/mods/

Examples:
    ${0##*/}                          # Download to ./archive/unreal_gold
    ${0##*/} -o /mnt/backup/unreal    # Download to custom location
    ${0##*/} --include-mods           # Download game assets + HD texture packs

Environment:
    GITHUB_TOKEN / GH_TOKEN    GitHub API token for authenticated requests

Mods downloaded (--include-mods):
    HD Textures 4K v3.5 (~5 GB)    OldUnreal.com via MediaFire (v3.0 fallback)

Notes:
    Only the 4K edition is available as a scriptable download. No LE edition
    exists at any reachable URL. If download fails, get it manually from:
      https://www.oldunreal.com/downloads/textures/
    Place extracted .utx files in: <output-dir>/mods/textures_4k/
EOF
}

# -- Mod Download --

# download_unreal_mods <mods_dir>
# Downloads all Unreal Gold mods into mods_dir. Non-fatal on individual failures.
download_unreal_mods () {
	local mods_dir="${1}"

	ensure_dir "${mods_dir}"

	# HD Textures 4K (only edition available as a scriptable download)
	log_info "Mods: Downloading HD Textures 4K v3.5"
	local textures_4k_dir="${mods_dir}/textures_4k"
	ensure_dir "${textures_4k_dir}"
	download_mod_best_effort \
		"Unreal HD Textures 4K v3.5" \
		"${mods_dir}/${UNREAL_HD_4K_FILENAME}" \
		"${UNREAL_HD_4K_URLS[@]}"
	echo ""

	# Pre-extract 4K pack into textures_4k/
	local archive="${mods_dir}/${UNREAL_HD_4K_FILENAME}"
	if [[ -f "${archive}" ]] && [[ -s "${archive}" ]]
	then
		if ! find "${textures_4k_dir}" -name "*.utx" -print -quit 2>/dev/null | grep -q .
		then
			log_step "Extracting ${UNREAL_HD_4K_FILENAME} into textures_4k/"
			if extract_mod_archive "${archive}" "${textures_4k_dir}"
			then
				log_success "Extracted: ${UNREAL_HD_4K_FILENAME}"
			else
				log_error "Failed to extract ${UNREAL_HD_4K_FILENAME} — textures may not install"
			fi
		else
			log_success "Already extracted: ${UNREAL_HD_4K_FILENAME}"
		fi
	fi
}

# -- Main --

main () {
	local output_dir="${SCRIPT_DIR}/../archive/unreal_gold"
	local include_mods="off"

	# Parse arguments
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

	# Resolve to absolute path
	ensure_dir "${output_dir}"
	output_dir="$(cd "${output_dir}" >/dev/null && pwd)"

	local patches_dir="${output_dir}/patches"
	ensure_dir "${patches_dir}"

	log_info "=== Unreal Gold Asset Downloader ==="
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

	# Step 2: Fetch patch metadata
	log_info "Step 2: Fetch patch metadata from GitHub"
	local metadata_file="${output_dir}/patch_metadata.json"
	fetch_releases_json "${PATCH_API_URL}" "${metadata_file}"
	echo ""

	# Step 3: Download all patch variants
	log_info "Step 3: Download patches (all architectures)"
	download_all_patches "${metadata_file}" "${patches_dir}" "${PATCH_FILTERS[@]}"
	echo ""

	# Step 4 (optional): Download mods
	if [[ "${include_mods}" == "on" ]]
	then
		log_info "Step 4: Download mods"
		download_unreal_mods "${output_dir}/mods"
		echo ""
		log_info "Step 5: Generate SHA256SUMS"
	else
		log_info "Step 4: Generate SHA256SUMS"
	fi
	generate_checksums "${output_dir}"
	echo ""

	log_info "=== Unreal Gold assets preserved successfully ==="
}

main "$@"
