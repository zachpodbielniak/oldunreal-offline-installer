#!/usr/bin/env bash
# download_all.sh - Download and preserve all OldUnreal game assets
# SPDX-License-Identifier: AGPL-3.0-or-later
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_VERSION="1.0"

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

# -- Usage --

print_help () {
	cat <<EOF
download_all.sh v${SCRIPT_VERSION} - Download all OldUnreal game assets for preservation

Usage: ${0##*/} [-h|--help] [--license] [-o|--output-dir <path>]
               [--games <game1,game2,...>]

Options:
    -h, --help          Show this help message
    --license           Show license (AGPLv3)
    -o, --output-dir    Base output directory (default: ./archive)
    --games             Comma-separated game list (default: unreal,ut99,ut2004)

Available games: unreal, ut99, ut2004

Examples:
    ${0##*/}                              # Download everything
    ${0##*/} --games unreal,ut99          # Only Unreal Gold and UT99
    ${0##*/} -o /mnt/backup/oldunreal     # Custom output directory

Environment:
    GITHUB_TOKEN / GH_TOKEN    GitHub API token for authenticated requests
EOF
}

# -- Main --

main () {
	local output_dir="${SCRIPT_DIR}/../archive"
	local games="unreal,ut99,ut2004"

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
			--games)
				[[ $# -lt 2 ]] && log_fatal "Missing value for ${1}"
				games="${2}"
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

	log_info "========================================="
	log_info " OldUnreal Full Asset Preservation"
	log_info "========================================="
	log_info "Output: ${output_dir}"
	log_info "Games: ${games}"
	echo ""

	local failed=0

	# Unreal Gold
	if [[ "${games}" == *"unreal"* ]]
	then
		log_info "--- Unreal Gold ---"
		"${SCRIPT_DIR}/download_unreal.sh" -o "${output_dir}/unreal_gold" || {
			log_error "Unreal Gold download failed"
			failed=$((failed + 1))
		}
		echo ""
	fi

	# UT99
	if [[ "${games}" == *"ut99"* ]]
	then
		log_info "--- UT99 (Unreal Tournament GOTY) ---"
		"${SCRIPT_DIR}/download_ut99.sh" -o "${output_dir}/ut99" || {
			log_error "UT99 download failed"
			failed=$((failed + 1))
		}
		echo ""
	fi

	# UT2004
	if [[ "${games}" == *"ut2004"* ]]
	then
		log_info "--- UT2004 ---"
		"${SCRIPT_DIR}/download_ut2004.sh" -o "${output_dir}/ut2004" || {
			log_error "UT2004 download failed"
			failed=$((failed + 1))
		}
		echo ""
	fi

	if [[ "${failed}" -gt 0 ]]
	then
		log_error "${failed} game(s) failed to download"
		exit 1
	fi

	log_info "========================================="
	log_info " All assets preserved successfully!"
	log_info "========================================="
}

main "$@"
