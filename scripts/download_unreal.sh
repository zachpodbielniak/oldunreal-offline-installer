#!/usr/bin/env bash
# download_unreal.sh - Download and preserve Unreal Gold game assets
# SPDX-License-Identifier: AGPL-3.0-or-later
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_VERSION="1.0"

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/download.sh
source "${SCRIPT_DIR}/lib/download.sh"
# shellcheck source=lib/github_patches.sh
source "${SCRIPT_DIR}/lib/github_patches.sh"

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

# -- Usage --

print_help () {
	cat <<EOF
download_unreal.sh v${SCRIPT_VERSION} - Download Unreal Gold assets for preservation

Usage: ${0##*/} [-h|--help] [--license] [-o|--output-dir <path>]

Options:
    -h, --help          Show this help message
    --license           Show license (AGPLv3)
    -o, --output-dir    Output directory (default: ./archive/unreal_gold)

Examples:
    ${0##*/}                          # Download to ./archive/unreal_gold
    ${0##*/} -o /mnt/backup/unreal    # Download to custom location

Environment:
    GITHUB_TOKEN / GH_TOKEN    GitHub API token for authenticated requests
EOF
}

# -- Main --

main () {
	local output_dir="${SCRIPT_DIR}/../archive/unreal_gold"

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

	# Step 4: Generate checksums
	log_info "Step 4: Generate SHA256SUMS"
	generate_checksums "${output_dir}"
	echo ""

	log_info "=== Unreal Gold assets preserved successfully ==="
}

main "$@"
