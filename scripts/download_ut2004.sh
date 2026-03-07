#!/usr/bin/env bash
# download_ut2004.sh - Download and preserve UT2004 game assets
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

# -- Usage --

print_help () {
	cat <<EOF
download_ut2004.sh v${SCRIPT_VERSION} - Download UT2004 assets for preservation

Usage: ${0##*/} [-h|--help] [--license] [-o|--output-dir <path>]

Options:
    -h, --help          Show this help message
    --license           Show license (AGPLv3)
    -o, --output-dir    Output directory (default: ./archive/ut2004)

Examples:
    ${0##*/}                          # Download to ./archive/ut2004
    ${0##*/} -o /mnt/backup/ut2004    # Download to custom location

Environment:
    GITHUB_TOKEN / GH_TOKEN    GitHub API token for authenticated requests

Notes:
    The primary mirrors and archive.org have different ISO versions (different
    sizes and checksums). Both are valid. The script tries primary mirrors first.
EOF
}

# -- Main --

main () {
	local output_dir="${SCRIPT_DIR}/../archive/ut2004"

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

	# Step 5: Generate checksums
	log_info "Step 5: Generate SHA256SUMS"
	generate_checksums "${output_dir}"
	echo ""

	log_info "=== UT2004 assets preserved successfully ==="
}

main "$@"
