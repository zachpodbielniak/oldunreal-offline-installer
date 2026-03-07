#!/usr/bin/env bash
# download_ut99.sh - Download and preserve UT99 (Unreal Tournament GOTY) game assets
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

# -- Usage --

print_help () {
	cat <<EOF
download_ut99.sh v${SCRIPT_VERSION} - Download UT99 (Unreal Tournament GOTY) assets for preservation

Usage: ${0##*/} [-h|--help] [--license] [-o|--output-dir <path>]

Options:
    -h, --help          Show this help message
    --license           Show license (AGPLv3)
    -o, --output-dir    Output directory (default: ./archive/ut99)

Examples:
    ${0##*/}                        # Download to ./archive/ut99
    ${0##*/} -o /mnt/backup/ut99    # Download to custom location

Environment:
    GITHUB_TOKEN / GH_TOKEN    GitHub API token for authenticated requests
EOF
}

# -- Main --

main () {
	local output_dir="${SCRIPT_DIR}/../archive/ut99"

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

	# Step 5: Generate checksums
	log_info "Step 5: Generate SHA256SUMS"
	generate_checksums "${output_dir}"
	echo ""

	log_info "=== UT99 assets preserved successfully ==="
}

main "$@"
