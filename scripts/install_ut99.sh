#!/usr/bin/env bash
# install_ut99.sh - Install UT99 (Unreal Tournament GOTY) from locally archived files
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

ISO_FILENAME="UT_GOTY_CD1.ISO"
ISO_SHA256="e184984ca88f001c5ddd52035d76cd64e266e26c74975161b5ed72366c74704f"
ISO_SIZE="649633792"

BP4_FILENAME="utbonuspack4-zip.7z"
BP4_SHA256="5b7a1080724a122a596c226c50d4dc7c2d7636ceaf067e9c12112014a170ffba"
BP4_SIZE="11268844"

DEFAULT_DEST="${XDG_DATA_HOME:-${HOME}/.local/share}/OldUnreal/UnrealTournament"

# Patterns to exclude when extracting the ISO
UNPACK_IGNORE_PATTERNS=(
	'System/UnrealTournament.ini'
	'System/User.ini'
	'System/*.bat'
	'System/*.dll'
	'System/*.exe'
	'Autorun.inf'
	'Setup.exe'
	'DirectX7'
	'GameSpy'
	'Microsoft'
	'NetGamesUSA.com'
	'System400'
	'System/*.ctt'
	'System/*.det'
	'System/*.elt'
	'System/*.est'
	'System/*.frt'
	'System/*.itt'
	'System/*.nlt'
	'System/*.ptt'
	'System/*.rut'
	# NOTE: .int is English locale — do NOT exclude it
)

# -- Usage --

print_help () {
	cat <<EOF
install_ut99.sh v${SCRIPT_VERSION} - Install UT99 from local archive

Usage: ${0##*/} [-h|--help] [--license] -s|--source <archive_dir>
               [-d|--destination <install_dir>] [--no-app] [--desktop]
               [--install-mods] [--texture-quality=le|4k]

Options:
    -h, --help               Show this help message
    --license                Show license (AGPLv3)
    -s, --source             Path to archive/ut99/ directory (required)
    -d, --destination        Install directory (default: ${DEFAULT_DEST})
    --app                    Create XDG application menu entry (default)
    --no-app                 Skip the application menu entry
    --desktop                Also drop a shortcut on the desktop
    --install-mods           Install mods from <source>/mods/ (requires --include-mods
                             to have been passed to download_ut99.sh first)
    --texture-quality=le|4k  HD texture quality to install (default: 4k)

Dependencies: bash, 7z or 7zz, tar
Mod dependencies: innoextract (optional), p7zip-plugins (for .rar mod archives)

Mods installed (--install-mods):
    Official Bonus Packs 1-3, HD Textures (le or 4k), Nali Weapons 3,
    Monster Hunt v613, Rocket Arena UT 1.60, Infiltration v2.9,
    ChaosUT v1.1, Thievery UT v1.7.5

Examples:
    ${0##*/} -s ./archive/ut99
    ${0##*/} -s ./archive/ut99 -d ~/Games/UT99
    ${0##*/} -s ./archive/ut99 --install-mods
    ${0##*/} -s ./archive/ut99 --install-mods --texture-quality=4k
EOF
}

# -- Helper Functions --

# find_linux_patch <patches_dir>
# Finds the appropriate Linux patch for the current architecture.
# UT99 patches are per-architecture (e.g., -Linux-amd64, -Linux-arm64).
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

	# Case-insensitive matching, try both uname and OldUnreal arch names
	local pattern
	for pattern in "*-[Ll]inux-${alt_arch}"* "*-[Ll]inux-${arch}"*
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

	# Fallback to generic linux
	for pattern in "*-[Ll]inux."* "*-[Ll]inux"*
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

# get_ue_system_suffix
# Returns the System folder suffix based on architecture (64, ARM64, or empty).
get_ue_system_suffix () {
	local arch
	arch="$(detect_arch)"

	case "${arch}" in
		x86_64)
			echo "64"
			;;
		aarch64)
			echo "ARM64"
			;;
		*)
			echo ""
			;;
	esac
}

# get_arch_binary_suffix
# Returns the binary suffix based on architecture (-amd64, -arm64, or empty).
get_arch_binary_suffix () {
	local arch
	arch="$(detect_arch)"

	case "${arch}" in
		x86_64)
			echo "-amd64"
			;;
		aarch64)
			echo "-arm64"
			;;
		*)
			echo ""
			;;
	esac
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
	local bp4_path="${source_dir}/${BP4_FILENAME}"
	local patches_dir="${source_dir}/patches"

	if [[ ! -f "${iso_path}" ]]
	then
		[[ -f "${source_dir}/UNREAL_GOLD.ISO" ]] && \
			log_fatal "This looks like an Unreal Gold archive — use install_unreal.sh instead"
		[[ -f "${source_dir}/UT2004.ISO" ]] && \
			log_fatal "This looks like a UT2004 archive — use install_ut2004.sh instead"
		log_fatal "ISO not found: ${iso_path}"
	fi
	[[ -f "${bp4_path}" ]] || log_fatal "Bonus Pack 4 not found: ${bp4_path}"

	local patch_file
	patch_file="$(find_linux_patch "${patches_dir}")" || \
		log_fatal "No Linux patch found in ${patches_dir} for architecture $(detect_arch)"

	log_info "=== UT99 Installer (from local archive) ==="
	log_info "Source:      ${source_dir}"
	log_info "Destination: ${dest_dir}"
	log_info "Patch:       ${patch_file##*/}"
	[[ "${install_mods}" == "on" ]] && log_info "Mods:        enabled (texture quality: ${texture_quality})"
	echo ""

	# Verify checksums
	log_info "Step 1: Verify file checksums"
	verify_file "${iso_path}" "${ISO_SHA256}" "${ISO_SIZE}" || \
		log_fatal "ISO checksum verification failed"
	log_success "ISO checksum verified"

	verify_file "${bp4_path}" "${BP4_SHA256}" "${BP4_SIZE}" || \
		log_fatal "Bonus Pack 4 checksum verification failed"
	log_success "Bonus Pack 4 checksum verified"
	echo ""

	# Confirm installation
	if ! prompt_yesno "Install UT99 to ${dest_dir}?"
	then
		log_info "Installation cancelled."
		exit 0
	fi
	echo ""

	ensure_dir "${dest_dir}"

	# Step 2: Extract ISO
	log_info "Step 2: Extract game files from ISO"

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
		-o"${dest_dir}" \
		"${exclude_args[@]}" || log_fatal "Failed to extract ISO"

	log_success "ISO extracted"
	echo ""

	# Step 3: Extract Bonus Pack 4
	log_info "Step 3: Extract Bonus Pack 4"
	"${sevenzip}" x "${bp4_path}" \
		-y -bsp1 -bso0 -bse2 -aoa \
		"${snl_flag}" \
		-o"${dest_dir}" || log_fatal "Failed to extract Bonus Pack 4"
	log_success "Bonus Pack 4 extracted"
	echo ""

	# Step 4: Apply Linux patch
	log_info "Step 4: Apply Linux patch"
	tar xf "${patch_file}" --overwrite -C "${dest_dir}" || \
		log_fatal "Failed to extract patch"
	log_success "Patch applied: ${patch_file##*/}"
	echo ""

	# Step 5: Unpack .uz compressed maps
	log_info "Step 5: Unpack compressed maps"

	local sys_suffix
	sys_suffix="$(get_ue_system_suffix)"
	local bin_suffix
	bin_suffix="$(get_arch_binary_suffix)"

	local ucc_bin="${dest_dir}/System${sys_suffix}/ucc-bin${bin_suffix}"

	if [[ ! -f "${ucc_bin}" ]]
	then
		log_error "ucc-bin not found at: ${ucc_bin}"
		log_error "Map decompression skipped. You may need to decompress .uz maps manually."
	else
		chmod +x "${ucc_bin}" 2>/dev/null || true

		local uz_count=0
		local uz_file
		for uz_file in "${dest_dir}/Maps"/*.unr.uz
		do
			[[ -f "${uz_file}" ]] || continue

			local map_basename="${uz_file##*/}"
			local map_uncompressed="${map_basename%.uz}"
			local target_path="${dest_dir}/Maps/${map_uncompressed}"

			if [[ -f "${target_path}" ]]
			then
				rm -f "${uz_file}"
				continue
			fi

			log_step "Decompressing: ${map_basename}"

			local decompress_staging="${dest_dir}/System${sys_suffix}/${map_uncompressed}"

			# ucc-bin must be run from its directory
			(cd "${dest_dir}/System${sys_suffix}" && \
				"${ucc_bin}" decompress "../Maps/${map_basename}" -nohomedir &>/dev/null) || {
				log_error "Failed to decompress: ${map_basename}"
				continue
			}

			if [[ -f "${decompress_staging}" ]]
			then
				mv -f "${decompress_staging}" "${target_path}"
				rm -f "${uz_file}"
				uz_count=$((uz_count + 1))
			fi
		done

		log_success "Decompressed ${uz_count} map(s)"
	fi
	echo ""

	# Step 6: Special fix - DM-Cybrosis copy
	log_info "Step 6: Apply game-specific fixes"
	local cybrosis_src="${dest_dir}/Maps/DM-Cybrosis][.unr"
	local cybrosis_dst="${dest_dir}/Maps/DOM-Cybrosis][.unr"

	if [[ -f "${cybrosis_src}" ]] && [[ ! -f "${cybrosis_dst}" ]]
	then
		cp "${cybrosis_src}" "${cybrosis_dst}"
		log_success "Copied DM-Cybrosis][.unr to DOM-Cybrosis][.unr"
	else
		log_step "Cybrosis fix not needed or already applied"
	fi
	echo ""

	# Step 7: Remove extra i18n files
	log_info "Step 7: Clean up localization files"
	local i18n_dir="${dest_dir}/SystemLocalized"
	if [[ -d "${i18n_dir}" ]]
	then
		# .int is English locale — keep it. Only remove actual translation files.
	local i18n_exts=("ctt" "det" "elt" "est" "frt" "kot" "itt" "nlt" "ptt" "rut" "smt" "tmt")
		local ext
		for ext in "${i18n_exts[@]}"
		do
			find "${i18n_dir}" -name "*.${ext}" -delete 2>/dev/null || true
			find "${dest_dir}/System" -name "*.${ext}" -delete 2>/dev/null || true
		done
		rmdir "${i18n_dir}" 2>/dev/null || true
		log_success "Localization files cleaned"
	else
		log_step "No SystemLocalized directory found, skipping"
	fi
	echo ""

	# Step 8 (optional): Install mods
	if [[ "${install_mods}" == "on" ]]
	then
		log_info "Step 8: Install mods"
		local mods_dir="${source_dir}/mods"

		if ! check_mods_downloaded "${source_dir}"
		then
			log_error "No mods found at ${mods_dir}"
			log_error "Re-run download_ut99.sh with --include-mods first"
		else
			# Back up files that TC mods (Infiltration) will overwrite.
			# Entry.unr is NOT in the patch — it comes from the ISO via .uz decompression.
			# If Infiltration overwrites it, the base game won't start (missing Credits.u).
			local entry_map="${dest_dir}/Maps/Entry.unr"
			local entry_backup
			entry_backup="$(mktemp)"
			if [[ -f "${entry_map}" ]]
			then
				cp -f "${entry_map}" "${entry_backup}"
			fi

			# Bonus Packs 1-3
			# BP1 + BP3 have wrapper dirs (auto-unwrapped by install_mod_archive)
			# BP2 has loose .unr files at root — extract directly into Maps/
			install_mod_archive "UT99 Bonus Pack 1" "${mods_dir}/utbonuspack-zip.zip" "${dest_dir}"
			install_mod_archive "UT99 Bonus Pack 2" "${mods_dir}/utbonuspack2-zip.zip" "${dest_dir}/Maps"
			install_mod_archive "UT99 Bonus Pack 3" "${mods_dir}/utbonuspack3-zip.zip" "${dest_dir}"

			# HD texture pack
			log_step "Installing HD texture pack (${texture_quality})"
			install_texture_pack "${mods_dir}" "${dest_dir}" "${texture_quality}"

			# Gameplay mods (each extracted to game root)
			install_mod_archive "Nali Weapons 3" "${mods_dir}/NW3Final.rar" "${dest_dir}"
			install_mod_archive "Monster Hunt v613" "${mods_dir}/MonsterHunt613.zip" "${dest_dir}"
			install_mod_archive "Rocket Arena UT 1.60" "${mods_dir}/RocketArenaUT160_Raw.zip" "${dest_dir}"
			install_mod_archive "Infiltration v2.9" "${mods_dir}/INF29man_full.zip" "${dest_dir}"

			# ChaosUT v1.1
			if [[ -f "${mods_dir}/chaosut_v1-1_full_nonumod.zip" ]]
			then
				install_mod_archive "ChaosUT v1.1" "${mods_dir}/chaosut_v1-1_full_nonumod.zip" "${dest_dir}"
			else
				log_step "ChaosUT v1.1 not downloaded — skipping (re-run download_ut99.sh --include-mods)"
			fi

			# Thievery UT v1.7.5 (.exe — requires innoextract)
			if [[ -f "${mods_dir}/ThieveryUT_-_1.7.5.exe" ]]
			then
				install_mod_archive "Thievery UT v1.7.5" "${mods_dir}/ThieveryUT_-_1.7.5.exe" "${dest_dir}"
			else
				log_step "Thievery UT v1.7.5 not downloaded — skipping (re-run download_ut99.sh --include-mods)"
			fi

			# Re-apply the patch to restore any core .u files that old mods (e.g.
			# Infiltration ships 2002-era UWindow.u/UMenu.u) may have downgraded.
			log_step "Re-applying patch to restore core files overwritten by mods"
			tar xf "${patch_file}" --overwrite -C "${dest_dir}" 2>/dev/null || \
				log_error "Failed to re-apply patch after mod install (non-fatal)"

			# Restore Entry.unr — patch doesn't include it (it comes from the ISO as
			# Entry.unr.uz). Infiltration's Entry.unr requires Credits.u which doesn't
			# exist; restoring the original lets base UT99 launch normally.
			if [[ -s "${entry_backup}" ]]
			then
				cp -f "${entry_backup}" "${entry_map}"
				log_step "Restored Entry.unr (overwritten by Infiltration)"
			fi
			rm -f "${entry_backup}"

			# Normalize any incorrectly-cased game dirs left by mod installs
			# (e.g. BP1 extracts to 'system/' lowercase on Linux)
			local _src _dst
			declare -A _case_map=(
				["system"]="System"
				["maps"]="Maps"
				["textures"]="Textures"
				["sounds"]="Sounds"
				["sound"]="Sounds"
				["music"]="Music"
				["animations"]="Animations"
			)
			for _src in "${!_case_map[@]}"
			do
				_dst="${dest_dir}/${_case_map[${_src}]}"
				if [[ -d "${dest_dir}/${_src}" ]] && [[ "${dest_dir}/${_src}" != "${_dst}" ]]
				then
					ensure_dir "${_dst}"
					cp -rf "${dest_dir}/${_src}/." "${_dst}/"
					rm -rf "${dest_dir}/${_src}"
				fi
			done
		fi
		echo ""
	fi

	# Step 8/9: Create desktop entries
	local bin_path="${dest_dir}/System${sys_suffix}/ut-bin${bin_suffix}"

	if [[ "${create_app_entry}" == "on" ]] || [[ "${create_desktop_shortcut}" == "on" ]]
	then
		# The Unreal Tournament plate logo names the game; Unreal.ico is the
		# generic engine icon, kept only as a fallback.
		local icon=""
		icon="$(resolve_desktop_icon "OldUnreal-UnrealTournament" \
			"${dest_dir}/Help/UnrealTournamentLogo.bmp" \
			"${dest_dir}/Help/Unreal.ico")" || {
			log_error "No icon artwork found under ${dest_dir}/Help; entry will use the system default"
			icon=""
		}
	fi

	if [[ "${create_app_entry}" == "on" ]]
	then
		log_info "Step 9a: Create application menu entry"
		create_desktop_entry \
			--file "$(xdg_applications_dir)/OldUnreal-UT99.desktop" \
			--name "Unreal Tournament: GOTY" \
			--comment "Arena first-person shooter, OldUnreal edition" \
			--exec "${bin_path}" \
			--icon "${icon}" \
			--keywords "UT;UT99;Unreal Tournament 1999;" \
			--wmclass "ut-bin${bin_suffix}"
		echo ""
	fi

	if [[ "${create_desktop_shortcut}" == "on" ]]
	then
		log_info "Step 9b: Create desktop shortcut"
		local desktop_dir
		desktop_dir="$(xdg_desktop_dir)"
		if [[ -d "${desktop_dir}" ]]
		then
			create_desktop_entry \
				--file "${desktop_dir}/UnrealTournament.desktop" \
				--name "Unreal Tournament: GOTY" \
				--comment "Arena first-person shooter, OldUnreal edition" \
				--exec "${bin_path}" \
				--icon "${icon}" \
				--keywords "UT;UT99;Unreal Tournament 1999;" \
				--wmclass "ut-bin${bin_suffix}"
		else
			log_step "No desktop directory at ${desktop_dir}, skipping"
		fi
		echo ""
	fi

	log_info "=== UT99 installed successfully ==="
	log_info "Launch: ${bin_path}"
}

main "$@"
