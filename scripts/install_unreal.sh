#!/usr/bin/env bash
# install_unreal.sh - Install Unreal Gold from locally archived files
# SPDX-License-Identifier: AGPL-3.0-or-later
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_VERSION="1.1"

# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=lib/download.sh
source "${SCRIPT_DIR}/lib/download.sh"
# shellcheck source=lib/mods.sh
source "${SCRIPT_DIR}/lib/mods.sh"

# -- Constants --

ISO_FILENAME="UNREAL_GOLD.ISO"
ISO_SHA256="7e360d0cc9e5533f38859819fd3cbfea7c475ecd428f9f433b5f8e1d5742cbca"
ISO_SIZE="676734976"

DEFAULT_DEST="${XDG_DATA_HOME:-${HOME}/.local/share}/OldUnreal/UnrealGold"

# Patterns to exclude when extracting the ISO
UNPACK_IGNORE_PATTERNS=(
	'SYSTEM/Unreal.ini'
	'SYSTEM/User.ini'
	'SYSTEM/*.bat'
	'SYSTEM/*.dll'
	'SYSTEM/*.exe'
	'AUTORUN.INF'
	'AUTOPLAY.EXE'
	'SETUP.EXE'
	'UNINSTAL.EXE'
	'DIRECTX7'
	'MANUALS/Acrobat'
	'SYSTEMLOCALIZED'
	'SYSTEM/*.ctt'
	'SYSTEM/*.det'
	'SYSTEM/*.elt'
	'SYSTEM/*.est'
	'SYSTEM/*.frt'
	'SYSTEM/*.itt'
	'SYSTEM/*.nlt'
	'SYSTEM/*.ptt'
	'SYSTEM/*.rut'
)

# Casing corrections: UPPERCASE|ProperCase
CASING_MAP=(
	"HELP|Help"
	"MANUALS|Manuals"
	"MAPS|Maps"
	"MUSIC|Music"
	"SOUNDS|Sounds"
	"SYSTEM|System"
	"TEXTURES|Textures"
)

# -- Usage --

print_help () {
	cat <<EOF
install_unreal.sh v${SCRIPT_VERSION} - Install Unreal Gold from local archive

Usage: ${0##*/} [-h|--help] [--license] -s|--source <archive_dir>
               [-d|--destination <install_dir>] [--no-app] [--desktop]
               [--install-mods] [--texture-quality=le|4k]

Options:
    -h, --help               Show this help message
    --license                Show license (AGPLv3)
    -s, --source             Path to archive/unreal_gold/ directory (required)
    -d, --destination        Install directory (default: ${DEFAULT_DEST})
    --app                    Create XDG application menu entry (default)
    --no-app                 Skip the application menu entry
    --desktop                Also drop a shortcut on the desktop
    --install-mods           Install mods from <source>/mods/ (requires --include-mods
                             to have been passed to download_unreal.sh first)
    --texture-quality=le|4k  HD texture quality to install (default: 4k)

Dependencies: bash, 7z or 7zz, tar
Mod dependencies: innoextract (optional, for .exe mod archives)

Examples:
    ${0##*/} -s ./archive/unreal_gold
    ${0##*/} -s ./archive/unreal_gold -d ~/Games/UnrealGold
    ${0##*/} -s ./archive/unreal_gold --install-mods
    ${0##*/} -s ./archive/unreal_gold --install-mods --texture-quality=4k
EOF
}

# -- Helper Functions --

# find_linux_patch <patches_dir>
# Finds the appropriate Linux patch file for the current architecture.
find_linux_patch () {
	local patches_dir="${1}"
	local arch
	arch="$(detect_arch)"

	# Map uname arch to OldUnreal patch naming (they use amd64/arm64, not x86_64/aarch64)
	local alt_arch
	case "${arch}" in
		x86_64)  alt_arch="amd64" ;;
		aarch64) alt_arch="arm64" ;;
		*)       alt_arch="${arch}" ;;
	esac

	# Try architecture-specific first, then generic -linux (case-insensitive)
	local pattern
	for pattern in "*-[Ll]inux-${alt_arch}"* "*-[Ll]inux-${arch}"* "*-[Ll]inux."* "*-[Ll]inux"*
	do
		local match
		# shellcheck disable=SC2086
		match="$(find "${patches_dir}" -maxdepth 1 -iname ${pattern} -type f 2>/dev/null | head -1)" || true
		if [[ -n "${match}" ]]
		then
			echo "${match}"
			return 0
		fi
	done

	return 1
}

# detect_7z_snl_flag
# Returns the appropriate symlink flag for the detected 7z version.
detect_7z_snl_flag () {
	local sevenzip
	sevenzip="$(detect_7z)"

	local version_output
	version_output="$("${sevenzip}" 2>&1 | head -2)" || true

	local version_regex='([0-9]+)\.([0-9]+)'
	if [[ "${version_output}" =~ ${version_regex} ]]
	then
		local major="${BASH_REMATCH[1]}"
		local minor="${BASH_REMATCH[2]}"
		if [[ "${major}" -gt 25 ]] || { [[ "${major}" -eq 25 ]] && [[ "${minor}" -ge 1 ]]; }
		then
			echo "-snld"
			return
		fi
	fi
	echo "-snl"
}

# -- Main --

main () {
	local source_dir=""
	local dest_dir="${DEFAULT_DEST}"
	local create_app_entry="on"
	local create_desktop_shortcut="off"
	local install_mods="off"
	local texture_quality="4k"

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
			-s|--source)
				[[ $# -lt 2 ]] && log_fatal "Missing value for ${1}"
				source_dir="${2}"
				shift
				;;
			-d|--destination)
				[[ $# -lt 2 ]] && log_fatal "Missing value for ${1}"
				dest_dir="${2}"
				shift
				;;
			--app)
				create_app_entry="on"
				;;
			--no-app)
				create_app_entry="off"
				;;
			--desktop)
				create_desktop_shortcut="on"
				;;
			--install-mods)
				install_mods="on"
				;;
			--texture-quality=*)
				texture_quality="${1#--texture-quality=}"
				if [[ "${texture_quality}" != "le" ]] && [[ "${texture_quality}" != "4k" ]]
				then
					log_fatal "Invalid texture quality '${texture_quality}'. Use 'le' or '4k'."
				fi
				;;
			*)
				log_fatal "Unknown argument: ${1}. Use -h for help."
				;;
		esac
		shift
	done

	if [[ -z "${source_dir}" ]]
	then
		log_fatal "Source directory is required (-s). Use -h for help."
	fi

	if [[ ! -d "${source_dir}" ]]
	then
		log_fatal "Source directory does not exist: ${source_dir}"
	fi

	# Resolve to absolute paths
	source_dir="$(cd "${source_dir}" >/dev/null && pwd)"
	ensure_dir "${dest_dir}"
	dest_dir="$(cd "${dest_dir}" >/dev/null && pwd)"

	# Check dependencies
	local sevenzip
	sevenzip="$(detect_7z)"
	check_dep tar

	# Verify source files
	local iso_path="${source_dir}/${ISO_FILENAME}"
	if [[ ! -f "${iso_path}" ]]
	then
		[[ -f "${source_dir}/UT_GOTY_CD1.ISO" ]] && \
			log_fatal "This looks like a UT99 archive — use install_ut99.sh instead"
		[[ -f "${source_dir}/UT2004.ISO" ]] && \
			log_fatal "This looks like a UT2004 archive — use install_ut2004.sh instead"
		log_fatal "ISO not found: ${iso_path}"
	fi

	local patches_dir="${source_dir}/patches"
	local patch_file
	patch_file="$(find_linux_patch "${patches_dir}")" || log_fatal "No Linux patch found in ${patches_dir}"

	log_info "=== Unreal Gold Installer (from local archive) ==="
	log_info "Source:      ${source_dir}"
	log_info "Destination: ${dest_dir}"
	log_info "Patch:       ${patch_file##*/}"
	[[ "${install_mods}" == "on" ]] && log_info "Mods:        enabled (texture quality: ${texture_quality})"
	echo ""

	# Verify ISO checksum
	log_info "Step 1: Verify ISO checksum"
	if ! verify_file "${iso_path}" "${ISO_SHA256}" "${ISO_SIZE}"
	then
		log_fatal "ISO checksum verification failed: ${iso_path}"
	fi
	log_success "ISO checksum verified"
	echo ""

	# Confirm installation
	if ! prompt_yesno "Install Unreal Gold to ${dest_dir}?"
	then
		log_info "Installation cancelled."
		exit 0
	fi
	echo ""

	ensure_dir "${dest_dir}"
	local staging_dir="${dest_dir}/.staging"

	# Step 2: Extract ISO to staging
	log_info "Step 2: Extract game files from ISO"
	ensure_dir "${staging_dir}"

	local exclude_args=()
	local pattern
	for pattern in "${UNPACK_IGNORE_PATTERNS[@]}"
	do
		exclude_args+=("-x!${pattern}")
	done

	local snl_flag
	snl_flag="$(detect_7z_snl_flag)"

	"${sevenzip}" x "${iso_path}" \
		-y -bsp1 -bso0 -bse2 -aoa \
		"${snl_flag}" \
		-o"${staging_dir}" \
		"${exclude_args[@]}" || log_fatal "Failed to extract ISO"

	log_success "ISO extracted to staging"
	echo ""

	# Step 3: Correct file casing
	log_info "Step 3: Correct file casing"
	local pair
	for pair in "${CASING_MAP[@]}"
	do
		local src_name="${pair%|*}"
		local dst_name="${pair#*|}"

		if [[ -d "${staging_dir}/${src_name}" ]]
		then
			log_step "${src_name} -> ${dst_name}"
			ensure_dir "${dest_dir}/${dst_name}"
			cp -rf "${staging_dir}/${src_name}/"* "${dest_dir}/${dst_name}/" || \
				log_fatal "Failed to copy ${src_name} to ${dst_name}"
		fi
	done

	rm -rf "${staging_dir}" || log_fatal "Failed to remove staging directory"
	log_success "File casing corrected"
	echo ""

	# Step 4: Apply Linux patch
	log_info "Step 4: Apply Linux patch"
	tar xf "${patch_file}" --overwrite -C "${dest_dir}" || \
		log_fatal "Failed to extract patch"
	log_success "Patch applied: ${patch_file##*/}"
	echo ""

	# Step 4b: Fix 227k config bug — Map=Index.unr references a non-existent map
	# The 227k patch ships DefaultLinux.ini with Map=Index.unr but Index.unr is not
	# included in the patch or the ISO.  Restore the original value (Entry.unr).
	local sed_targets=(
		"${dest_dir}/System/DefaultLinux.ini"
		"${dest_dir}/System/Default.ini"
		"${dest_dir}/System64/DefaultLinux.ini"
		"${dest_dir}/SystemARM64/DefaultLinux.ini"
	)
	local ini_file
	for ini_file in "${sed_targets[@]}"
	do
		if [[ -f "${ini_file}" ]]
		then
			sed -i 's/^Map=Index\.unr\r\?$/Map=Entry.unr/' "${ini_file}"
		fi
	done

	# Step 5: Remove extra i18n files
	log_info "Step 5: Clean up localization files"
	local i18n_dir="${dest_dir}/SystemLocalized"
	if [[ -d "${i18n_dir}" ]]
	then
		local i18n_exts=("ctt" "det" "elt" "est" "frt" "kot" "itt" "nlt" "ptt" "rut" "smt" "tmt")
		local ext
		for ext in "${i18n_exts[@]}"
		do
			find "${i18n_dir}" -name "*.${ext}" -delete 2>/dev/null || true
			# Also remove from System/ if duplicates exist
			find "${dest_dir}/System" -name "*.${ext}" -delete 2>/dev/null || true
		done
		# Remove SystemLocalized if empty
		rmdir "${i18n_dir}" 2>/dev/null || true
		log_success "Localization files cleaned"
	else
		log_step "No SystemLocalized directory found, skipping"
	fi
	echo ""

	# Step 6 (optional): Install mods
	if [[ "${install_mods}" == "on" ]]
	then
		log_info "Step 6: Install mods"
		local mods_dir="${source_dir}/mods"

		if ! check_mods_downloaded "${source_dir}"
		then
			log_error "No mods found at ${mods_dir}"
			log_error "Re-run download_unreal.sh with --include-mods first"
		else
			# Install HD texture pack
			log_step "Installing HD texture pack (${texture_quality})"
			install_texture_pack "${mods_dir}" "${dest_dir}" "${texture_quality}"
		fi
		echo ""
	fi

	# Resolve architecture-specific binary and create a convenience symlink
	local arch
	arch="$(detect_arch)"
	local sys_suffix=""
	local bin_suffix=""
	case "${arch}" in
		x86_64)  sys_suffix="64"; bin_suffix="-amd64" ;;
		aarch64) sys_suffix="ARM64"; bin_suffix="-arm64" ;;
	esac
	local bin_path="${dest_dir}/System${sys_suffix}/unreal-bin${bin_suffix}"
	# Create arch-neutral symlink so desktop entries / launchers work without knowing the arch
	if [[ -f "${bin_path}" ]] && [[ ! -e "${dest_dir}/System${sys_suffix}/unreal-bin" ]]
	then
		ln -sf "unreal-bin${bin_suffix}" "${dest_dir}/System${sys_suffix}/unreal-bin"
	fi

	# Step 6/7: Create desktop entries
	if [[ "${create_app_entry}" == "on" ]] || [[ "${create_desktop_shortcut}" == "on" ]]
	then
		# The Unreal Gold plate logo names the game; Unreal.ico is the generic
		# engine icon, kept only as a fallback.
		local icon=""
		icon="$(resolve_desktop_icon "OldUnreal-UnrealGold" \
			"${dest_dir}/Help/Logo.bmp" \
			"${dest_dir}/Help/Unreal.ico")" || {
			log_error "No icon artwork found under ${dest_dir}/Help; entry will use the system default"
			icon=""
		}
	fi

	if [[ "${create_app_entry}" == "on" ]]
	then
		log_info "Step 7a: Create application menu entry"
		create_desktop_entry \
			--file "$(xdg_applications_dir)/OldUnreal-UnrealGold.desktop" \
			--name "Unreal Gold" \
			--comment "Single-player first-person shooter, OldUnreal edition" \
			--exec "${bin_path}" \
			--icon "${icon}" \
			--keywords "Unreal;Unreal Gold;" \
			--wmclass "unreal-bin${bin_suffix}"
		echo ""
	fi

	if [[ "${create_desktop_shortcut}" == "on" ]]
	then
		log_info "Step 7b: Create desktop shortcut"
		local desktop_dir
		desktop_dir="$(xdg_desktop_dir)"
		if [[ -d "${desktop_dir}" ]]
		then
			create_desktop_entry \
				--file "${desktop_dir}/UnrealGold.desktop" \
				--name "Unreal Gold" \
				--comment "Single-player first-person shooter, OldUnreal edition" \
				--exec "${bin_path}" \
				--icon "${icon}" \
				--keywords "Unreal;Unreal Gold;" \
				--wmclass "unreal-bin${bin_suffix}"
		else
			log_step "No desktop directory at ${desktop_dir}, skipping"
		fi
		echo ""
	fi

	log_info "=== Unreal Gold installed successfully ==="
	log_info "Launch: ${bin_path}"
}

main "$@"
