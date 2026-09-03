#!/usr/bin/env bash
# install_ut2004.sh - Install UT2004 from locally archived files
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

ISO_FILENAME="UT2004.ISO"

# Primary mirrors version
ISO_PRIMARY_SHA256="43e9182ae20bcbc0f6f4588fee6c1b336c261f1465403118a1973b09b1a22541"
ISO_PRIMARY_SIZE="2995322880"

# Archive.org version (different, but valid)
ISO_BACKUP_SHA256="7ae95242aa23d5e31b353811e1e920a4377fa53cf728b8edcb17006b7f3c4e97"
ISO_BACKUP_SIZE="3751510016"

DEFAULT_DEST="${XDG_DATA_HOME:-${HOME}/.local/share}/OldUnreal/UT2004"

# Patterns to exclude when extracting the ISO
UNPACK_IGNORE_PATTERNS=(
	'AutoRunData'
	'Disk1/layout.bin'
	'Disk1/Setup.*'
	'Disk1/setup.*'
	'SoNow'
	'*.*'
)

# Folder mappings from unshielded data to game directories
# Format: source_folder|target_folder (empty target = game root)
INSTALL_FOLDER_MAP=(
	'All_Animations|Animations'
	'All_Benchmark|Benchmark'
	'All_ForceFeedback|ForceFeedback'
	'All_Help|Help'
	'All_KarmaData|KarmaData'
	'All_Maps|Maps'
	'All_Music|Music'
	'All_StaticMeshes|StaticMeshes'
	'All_Textures|Textures'
	'All_Web|Web'
	'All_UT2004.EXE|System'
	'English_Manual|Manual'
	'English_Sounds_Speech_System_Help|'
)

# -- Usage --

print_help () {
	cat <<EOF
install_ut2004.sh v${SCRIPT_VERSION} - Install UT2004 from local archive

Usage: ${0##*/} [-h|--help] [--license] -s|--source <archive_dir>
               [-d|--destination <install_dir>] [--no-app] [--desktop]
               [--install-mods] [--texture-quality=le|4k]

Options:
    -h, --help               Show this help message
    --license                Show license (AGPLv3)
    -s, --source             Path to archive/ut2004/ directory (required)
    -d, --destination        Install directory (default: ${DEFAULT_DEST})
    --app                    Create XDG application menu entry (default)
    --no-app                 Skip the application menu entry
    --desktop                Also drop a shortcut on the desktop
    --install-mods           Install mods from <source>/mods/ (requires --include-mods
                             to have been passed to download_ut2004.sh first)

Dependencies: bash, 7z or 7zz, tar, unshield

Mods installed (--install-mods):
    ECE Bonus Pack v1.0, ChaosUT2 Evolution v3.76,
    Ballistic Weapons v2.1, Killing Floor v2.52, ONS Bonus Map Pack,
    ONS Torlan Map Pack

Examples:
    ${0##*/} -s ./archive/ut2004
    ${0##*/} -s ./archive/ut2004 -d ~/Games/UT2004
    ${0##*/} -s ./archive/ut2004 --install-mods
    ${0##*/} -s ./archive/ut2004 --install-mods --texture-quality=4k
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

	# Case-insensitive matching (patches may use -Linux or -linux)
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

# resolve_unshield <source_dir> <result_var>
# Finds unshield binary: archive deps dir -> system PATH -> live download.
# Sets the named variable to the path of the usable unshield binary.
resolve_unshield () {
	local _src_dir="${1}"
	local _result_var="${2}"
	local arch
	arch="$(detect_arch)"

	# Map uname arch to OldUnreal dep naming
	local dep_suffix
	case "${arch}" in
		x86_64)  dep_suffix="amd64" ;;
		aarch64) dep_suffix="arm64" ;;
		*)       dep_suffix="" ;;
	esac

	# 1. Check archive deps dir (from download script)
	if [[ -n "${dep_suffix}" ]]
	then
		local archive_bin="${_src_dir}/deps/unshield-${dep_suffix}"
		if [[ -f "${archive_bin}" ]]
		then
			chmod +x "${archive_bin}" 2>/dev/null || true
			log_step "Using archived unshield: ${archive_bin}"
			printf -v "${_result_var}" '%s' "${archive_bin}"
			return 0
		fi
	fi

	# 2. Check system PATH
	if command -v unshield &>/dev/null
	then
		log_step "Using system unshield"
		printf -v "${_result_var}" '%s' "unshield"
		return 0
	fi

	# 3. Download pre-compiled binary as last resort
	if [[ -n "${dep_suffix}" ]]
	then
		local download_url="https://raw.githubusercontent.com/OldUnreal/FullGameInstallers/master/Linux/deps/unshield-${dep_suffix}"
		local tmp_bin="${_src_dir}/deps/unshield-${dep_suffix}"

		log_step "Downloading unshield binary..."
		ensure_dir "${_src_dir}/deps"
		if download_file "${download_url}" "${tmp_bin}"
		then
			chmod +x "${tmp_bin}"
			log_success "Downloaded unshield to ${tmp_bin}"
			printf -v "${_result_var}" '%s' "${tmp_bin}"
			return 0
		fi
	fi

	log_fatal "unshield not found. Install it (Fedora: unshield, Debian: unshield) or re-run the download script to archive deps."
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
	local texture_quality="le"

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

	# Resolve to absolute paths (symlinks and tool invocations need this)
	source_dir="$(cd "${source_dir}" >/dev/null && pwd)"
	ensure_dir "${dest_dir}"
	dest_dir="$(cd "${dest_dir}" >/dev/null && pwd)"

	# Check dependencies
	local sevenzip
	sevenzip="$(detect_7z)"
	check_dep tar

	# Resolve unshield: archive deps -> system -> live download
	local unshield_bin=""
	resolve_unshield "${source_dir}" unshield_bin

	# Verify source files
	local iso_path="${source_dir}/${ISO_FILENAME}"
	local patches_dir="${source_dir}/patches"

	if [[ ! -f "${iso_path}" ]]
	then
		[[ -f "${source_dir}/UNREAL_GOLD.ISO" ]] && \
			log_fatal "This looks like an Unreal Gold archive — use install_unreal.sh instead"
		[[ -f "${source_dir}/UT_GOTY_CD1.ISO" ]] && \
			log_fatal "This looks like a UT99 archive — use install_ut99.sh instead"
		log_fatal "ISO not found: ${iso_path}"
	fi

	local patch_file
	patch_file="$(find_linux_patch "${patches_dir}")" || \
		log_fatal "No Linux patch found in ${patches_dir}"

	log_info "=== UT2004 Installer (from local archive) ==="
	log_info "Source:      ${source_dir}"
	log_info "Destination: ${dest_dir}"
	log_info "Patch:       ${patch_file##*/}"
	[[ "${install_mods}" == "on" ]] && log_info "Mods:        enabled (texture quality: ${texture_quality})"
	echo ""

	# Verify ISO checksum (accept either primary or archive.org version)
	log_info "Step 1: Verify ISO checksum"
	local both_sha256="${ISO_PRIMARY_SHA256};;${ISO_BACKUP_SHA256}"
	local both_sizes="${ISO_PRIMARY_SIZE};;${ISO_BACKUP_SIZE}"

	if ! verify_file "${iso_path}" "${both_sha256}" "${both_sizes}"
	then
		log_fatal "ISO checksum verification failed (neither primary nor archive.org hash matched)"
	fi
	log_success "ISO checksum verified"
	echo ""

	# Confirm installation
	if ! prompt_yesno "Install UT2004 to ${dest_dir}?"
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

	# Step 3: Symlink cab/hdr files and run unshield
	log_info "Step 3: Unpack install CABs"

	local cabs_dir="${staging_dir}/Cabs"
	local data_dir="${staging_dir}/Data"

	# Clean up any previous cabs dir
	rm -rf "${cabs_dir}" 2>/dev/null || true
	ensure_dir "${cabs_dir}"
	ensure_dir "${data_dir}"

	# Symlink all .cab and .hdr files from Disk* directories into Cabs/
	local disk_folder
	for disk_folder in "${staging_dir}"/Disk*
	do
		[[ -d "${disk_folder}" ]] || continue

		local cab_file
		for cab_file in "${disk_folder}"/*.cab "${disk_folder}"/*.hdr
		do
			[[ -f "${cab_file}" ]] || continue
			local basename="${cab_file##*/}"
			ln -fs "${cab_file}" "${cabs_dir}/${basename}"
		done
	done

	log_step "Running unshield to extract CAB data..."
	"${unshield_bin}" -d "${data_dir}" x "${cabs_dir}/data1.cab" || \
		log_fatal "Failed to unpack CABs with unshield"

	# Clean up cabs dir
	rm -rf "${cabs_dir}"
	log_success "CABs unpacked"
	echo ""

	# Step 4: Install files from staged data
	log_info "Step 4: Install game files"

	# Remove Windows-only files from staged data
	rm -f "${data_dir}/All_UT2004.EXE/"*.exe 2>/dev/null || true
	rm -f "${data_dir}/English_Sounds_Speech_System_Help/System/"*.bat 2>/dev/null || true
	rm -f "${data_dir}/English_Sounds_Speech_System_Help/System/"*.dll 2>/dev/null || true
	rm -f "${data_dir}/English_Sounds_Speech_System_Help/System/"*.exe 2>/dev/null || true

	# Handle Steam install: rename lowercase 'maps' to 'Maps'
	if [[ -d "${dest_dir}/maps" ]] && [[ ! -d "${dest_dir}/Maps" ]]
	then
		mv "${dest_dir}/maps" "${dest_dir}/Maps"
	fi

	# Check for US_License.int (present in archive.org ISO)
	if [[ -d "${data_dir}/US_License.int" ]]
	then
		INSTALL_FOLDER_MAP+=('US_License.int|System')
	fi

	local pair
	for pair in "${INSTALL_FOLDER_MAP[@]}"
	do
		local src_name="${pair%|*}"
		local dst_name="${pair#*|}"
		local target="${dest_dir}"

		if [[ -n "${dst_name}" ]]
		then
			ensure_dir "${dest_dir}/${dst_name}"
			target="${dest_dir}/${dst_name}"
		fi

		if [[ -d "${data_dir}/${src_name}" ]]
		then
			log_step "Installing: ${src_name} -> ${dst_name:-<root>}"
			cp -rf "${data_dir}/${src_name}/"* "${target}/" || \
				log_fatal "Failed to copy ${src_name}"
		fi
	done

	# Clean up staging
	log_step "Removing staging files"
	rm -rf "${staging_dir}" || log_fatal "Failed to remove staging directory"
	log_success "Game files installed"
	echo ""

	# Step 5: Apply Linux patch
	log_info "Step 5: Apply Linux patch"
	tar xf "${patch_file}" --overwrite -C "${dest_dir}" || \
		log_fatal "Failed to extract patch"
	log_success "Patch applied: ${patch_file##*/}"
	echo ""

	# Step 6: UT2004 special fixes
	log_info "Step 6: Apply game-specific fixes"

	local ut2004_ini="${dest_dir}/System/UT2004.ini"
	if [[ -f "${ut2004_ini}" ]]
	then
		if grep -q 'MainMenuClass=GUI2K4.UT2K4MainMenu$' "${ut2004_ini}" 2>/dev/null
		then
			sed -i 's/MainMenuClass=GUI2K4\.UT2K4MainMenu$/MainMenuClass=GUI2K4.UT2K4MainMenuWS/' \
				"${ut2004_ini}"
			log_success "Fixed MainMenuClass in UT2004.ini"
		else
			log_step "MainMenuClass already correct or not found"
		fi
	fi

	# Also fix user config if it exists
	local user_ini="${HOME}/.ut2004/System/UT2004.ini"
	if [[ -f "${user_ini}" ]]
	then
		if grep -q 'MainMenuClass=GUI2K4.UT2K4MainMenu$' "${user_ini}" 2>/dev/null
		then
			sed -i 's/MainMenuClass=GUI2K4\.UT2K4MainMenu$/MainMenuClass=GUI2K4.UT2K4MainMenuWS/' \
				"${user_ini}"
			log_success "Fixed MainMenuClass in user UT2004.ini"
		fi
	fi
	echo ""

	# Step 7 (optional): Install mods
	if [[ "${install_mods}" == "on" ]]
	then
		log_info "Step 7: Install mods"
		local mods_dir="${source_dir}/mods"

		if ! check_mods_downloaded "${source_dir}"
		then
			log_error "No mods found at ${mods_dir}"
			log_error "Re-run download_ut2004.sh with --include-mods first"
		else
			# ECE Bonus Pack v1.0: Linux-native tar.bz2 from Unreal Archive
			install_mod_archive "ECE Bonus Pack v1.0" \
				"${mods_dir}/ut2004-ECEBonusPack.tar.bz2" "${dest_dir}"

			# Gameplay mods (extract to game root)
			install_mod_archive "ChaosUT2 Evolution v3.76" \
				"${mods_dir}/cut_376_full_zip.zip" "${dest_dir}"
			install_mod_archive "Ballistic Weapons v2.1" \
				"${mods_dir}/BallisticV21_ZIP.zip" "${dest_dir}"
			install_mod_archive "Killing Floor v2.52" \
				"${mods_dir}/KillingFloor252.zip" "${dest_dir}"

			# ONS Bonus has loose .ut2 files — extract directly into Maps/
			# ONS Torlan has wrapper dir (ONS-Torlan-MapPack/maps/*.ut2); extract to
			# staging manually so we can pull the inner maps/ contents into Maps/
			install_mod_archive "ONS Bonus Map Pack" \
				"${mods_dir}/UT2004-ONSBonusMapPack.zip" "${dest_dir}/Maps"

			local torlan_archive="${mods_dir}/onstorlanmappack.zip"
			if [[ -f "${torlan_archive}" ]]
			then
				log_step "Installing mod: ONS Torlan Map Pack"
				local torlan_staging
				torlan_staging="$(mktemp -d)"
				if extract_mod_archive "${torlan_archive}" "${torlan_staging}"
				then
					# Archive layout: ONS-Torlan-MapPack/{maps,music,sound,static mesh,textures}/
					# Map each subdir to the correct game directory (case + name differ from game dirs)
					local torlan_root="${torlan_staging}/ONS-Torlan-MapPack"
					local torlan_map
					declare -A torlan_dir_map=(
						["maps"]="Maps"
						["music"]="Music"
						["sound"]="Sounds"
						["static mesh"]="StaticMeshes"
						["textures"]="Textures"
					)
					for torlan_map in "${!torlan_dir_map[@]}"
					do
						local torlan_src="${torlan_root}/${torlan_map}"
						local torlan_dst="${dest_dir}/${torlan_dir_map[${torlan_map}]}"
						if [[ -d "${torlan_src}" ]]
						then
							ensure_dir "${torlan_dst}"
							cp -rf "${torlan_src}/." "${torlan_dst}/"
						fi
					done
					log_success "Installed: ONS Torlan Map Pack"
				else
					log_error "Failed to extract ONS Torlan Map Pack — skipping"
				fi
				rm -rf "${torlan_staging}"
			else
				log_error "Mod not downloaded, skipping: ONS Torlan Map Pack"
			fi

			# Normalize any incorrectly-cased game dirs left by mod installs.
			# Maps each known variant (lowercase, singular, spaced) to the canonical name.
			local _src _dst
			declare -A _case_map=(
				["maps"]="Maps"
				["textures"]="Textures"
				["sounds"]="Sounds"
				["sound"]="Sounds"
				["music"]="Music"
				["animations"]="Animations"
				["staticmeshes"]="StaticMeshes"
				["static mesh"]="StaticMeshes"
				["staticmesh"]="StaticMeshes"
				["system"]="System"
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

	# Step 7/8: Create desktop entries
	# The game binary keeps its name across architectures; only the System
	# directory changes.
	local sys_suffix=""
	case "$(detect_arch)" in
		aarch64) sys_suffix="ARM64" ;;
	esac
	local bin_path="${dest_dir}/System${sys_suffix}/UT2004"

	if [[ "${create_app_entry}" == "on" ]] || [[ "${create_desktop_shortcut}" == "on" ]]
	then
		# Help/Unreal.ico holds the UT2004 logo in several sizes and colour
		# depths; the best frame is picked and themed by resolve_desktop_icon.
		local icon=""
		icon="$(resolve_desktop_icon "OldUnreal-UT2004" \
			"${dest_dir}/Help/Unreal.ico" \
			"${dest_dir}/Help/UT2004Logo.bmp")" || {
			log_error "No icon artwork found under ${dest_dir}/Help; entry will use the system default"
			icon=""
		}
	fi

	if [[ "${create_app_entry}" == "on" ]]
	then
		log_info "Step 8a: Create application menu entry"
		create_desktop_entry \
			--file "$(xdg_applications_dir)/OldUnreal-UT2004.desktop" \
			--name "Unreal Tournament 2004" \
			--comment "Arena first-person shooter, OldUnreal edition" \
			--exec "${bin_path}" \
			--icon "${icon}" \
			--keywords "UT2004;UT2K4;Unreal;" \
			--wmclass "UT2004"
		echo ""
	fi

	if [[ "${create_desktop_shortcut}" == "on" ]]
	then
		log_info "Step 8b: Create desktop shortcut"
		local desktop_dir
		desktop_dir="$(xdg_desktop_dir)"
		if [[ -d "${desktop_dir}" ]]
		then
			create_desktop_entry \
				--file "${desktop_dir}/UT2004.desktop" \
				--name "Unreal Tournament 2004" \
				--comment "Arena first-person shooter, OldUnreal edition" \
				--exec "${bin_path}" \
				--icon "${icon}" \
				--keywords "UT2004;UT2K4;Unreal;" \
				--wmclass "UT2004"
		else
			log_step "No desktop directory at ${desktop_dir}, skipping"
		fi
		echo ""
	fi

	log_info "=== UT2004 installed successfully ==="
	log_info "Launch: ${bin_path}"
}

main "$@"
