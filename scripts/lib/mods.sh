#!/usr/bin/env bash
# mods.sh - Shared mod download and install helpers for OldUnreal preservation scripts
# SPDX-License-Identifier: AGPL-3.0-or-later

[[ -n "${_LIB_MODS_LOADED:-}" ]] && return 0
_LIB_MODS_LOADED=1

# -- Downloading --

# is_valid_archive <file_path>
# Checks the file's magic bytes to confirm it is a real archive (not an HTML error page).
# Returns 0 if the file looks like a known archive format, 1 otherwise.
is_valid_archive () {
	local file="${1}"

	# Read first 8 bytes as hex to check magic numbers
	local magic
	magic="$(od -An -N8 -tx1 "${file}" 2>/dev/null | tr -d ' \n')"

	case "${magic}" in
		# ZIP: PK\x03\x04 or PK\x05\x06 (empty) or PK\x07\x08 (spanning)
		504b03*|504b05*|504b07*)
			return 0 ;;
		# 7z: 37 7a bc af 27 1c
		377abcaf271c*)
			return 0 ;;
		# RAR: Rar! (52 61 72 21)
		52617221*)
			return 0 ;;
		# PE/EXE: MZ (4d 5a)
		4d5a*)
			return 0 ;;
		# gzip: \x1f\x8b
		1f8b*)
			return 0 ;;
		# bzip2: BZ (42 5a)
		425a*)
			return 0 ;;
	esac

	return 1
}

# download_mod_best_effort <name> <output_path> <url...>
# Tries each URL in order. On all failures: logs error and returns 0 (graceful).
# Skips download if file already exists and is a valid archive.
# Validates magic bytes to catch HTML error pages returned as HTTP 200.
download_mod_best_effort () {
	local name="${1}"
	local output_path="${2}"
	shift 2

	# Skip if already present, non-empty, and a valid archive
	if [[ -f "${output_path}" ]] && [[ -s "${output_path}" ]] && is_valid_archive "${output_path}"
	then
		log_success "Already downloaded: ${name}"
		return 0
	fi

	# Remove any pre-existing invalid file (e.g. a previously cached HTML page)
	rm -f "${output_path}" 2>/dev/null || true

	local url
	for url in "$@"
	do
		log_step "Downloading ${name} from: ${url}"
		if download_file "${url}" "${output_path}"
		then
			if [[ -s "${output_path}" ]] && is_valid_archive "${output_path}"
			then
				log_success "Downloaded: ${name}"
				return 0
			fi
			# File is empty or an HTML error page — try next mirror
			log_error "Response from ${url} is not a valid archive — trying next..."
			rm -f "${output_path}" 2>/dev/null || true
		else
			log_error "Failed from ${url}, trying next..."
			rm -f "${output_path}" 2>/dev/null || true
		fi
	done

	log_error "Could not download '${name}' from any source — skipping"
	return 0
}

# -- Extraction --

# extract_mod_archive <archive_path> <dest_dir>
# Extracts a mod archive to dest_dir. Returns 1 on failure.
# Handles: .zip .7z .rar .tar.gz .tgz .tar.bz2 .tar .exe
# For .rar: requires 7z with RAR plugin (p7zip-plugins on Fedora).
# For .exe InnoSetup installers: tries innoextract first, falls back to 7z.
extract_mod_archive () {
	local archive="${1}"
	local dest="${2}"

	ensure_dir "${dest}"

	local sevenzip
	sevenzip="$(detect_7z)"

	case "${archive}" in
		*.tar.gz|*.tgz)
			tar xzf "${archive}" --overwrite -C "${dest}" || return 1
			;;
		*.tar.bz2|*.tbz2)
			tar xjf "${archive}" --overwrite -C "${dest}" || return 1
			;;
		*.tar)
			tar xf "${archive}" --overwrite -C "${dest}" || return 1
			;;
		*.exe)
			# InnoSetup installers: innoextract extracts {app}/* to dest
			if command -v innoextract &>/dev/null
			then
				local staging
				staging="$(mktemp -d)"
				if innoextract -e -d "${staging}" "${archive}" 2>/dev/null
				then
					# innoextract puts game files under {staging}/app/ or {staging}/
					if [[ -d "${staging}/app" ]]
					then
						cp -rf "${staging}/app/." "${dest}/"
					else
						cp -rf "${staging}/." "${dest}/"
					fi
					rm -rf "${staging}"
					return 0
				fi
				rm -rf "${staging}"
				log_error "innoextract failed for ${archive##*/} — trying 7z fallback"
			fi
			# Fallback: 7z handles self-extracting ZIP archives but not InnoSetup
			"${sevenzip}" x -y -aoa -o"${dest}" "${archive}" 2>/dev/null || return 1
			;;
		*.zip|*.7z|*.rar)
			"${sevenzip}" x -y -aoa -o"${dest}" "${archive}" || return 1
			;;
		*)
			log_error "Unknown archive format: ${archive##*/}"
			return 1
			;;
	esac

	return 0
}

# -- Texture Packs --

# install_texture_pack <mods_dir> <game_dir> <quality>
# Installs .utx files from mods/textures_<quality>/ into the game's Textures/ dir.
# quality: "le" or "4k"
# Non-fatal: logs errors and returns 0 if pack not available.
install_texture_pack () {
	local mods_dir="${1}"
	local game_dir="${2}"
	local quality="${3}"

	local pack_dir="${mods_dir}/textures_${quality}"

	if [[ ! -d "${pack_dir}" ]]
	then
		log_error "Texture pack '${quality}' not found at: ${pack_dir}"
		log_error "Re-run the download script with --include-mods to get texture packs"
		return 0
	fi

	# Count available .utx files
	local utx_count
	utx_count="$(find "${pack_dir}" -name "*.utx" 2>/dev/null | wc -l)"

	if [[ "${utx_count}" -eq 0 ]]
	then
		log_error "No .utx files found in texture pack: ${pack_dir}"
		return 0
	fi

	local textures_dir="${game_dir}/Textures"
	ensure_dir "${textures_dir}"

	log_step "Installing ${quality} textures (${utx_count} files)"

	local copied=0
	local utx_file
	while IFS= read -r -d '' utx_file
	do
		# Flatten: copy all .utx files directly into the Textures/ dir
		# regardless of any nested subdirectory structure in the pack
		cp -f "${utx_file}" "${textures_dir}/" || {
			log_error "Failed to copy: ${utx_file##*/}"
			continue
		}
		copied=$((copied + 1))
	done < <(find "${pack_dir}" -name "*.utx" -print0)

	log_success "Installed ${copied}/${utx_count} HD texture file(s) (${quality})"
}

# -- Status Checks --

# check_mods_downloaded <game_archive_dir>
# Returns 0 if mods/ dir exists under game_archive_dir and contains at least one file.
check_mods_downloaded () {
	local archive_dir="${1}"
	local mods_dir="${archive_dir}/mods"

	if [[ ! -d "${mods_dir}" ]]
	then
		return 1
	fi

	if find "${mods_dir}" -type f -print -quit 2>/dev/null | grep -q .
	then
		return 0
	fi

	return 1
}

# -- Mod Install Helper --

# install_mod_archive <name> <archive_path> <dest_dir>
# Extracts a single mod archive into dest_dir. Graceful on failure.
# Automatically detects and unwraps single-directory wrappers (e.g. if the
# archive contains only "ModName/{Maps,System,...}", the wrapper is stripped
# so contents go directly into dest_dir).
install_mod_archive () {
	local name="${1}"
	local archive="${2}"
	local dest="${3}"

	if [[ ! -f "${archive}" ]]
	then
		log_error "Mod not downloaded, skipping: ${name}"
		return 0
	fi

	log_step "Installing mod: ${name}"

	# Extract into a staging directory first
	local staging
	staging="$(mktemp -d)"

	if ! extract_mod_archive "${archive}" "${staging}"
	then
		log_error "Failed to extract mod '${name}' — skipping"
		rm -rf "${staging}"
		return 0
	fi

	# Unwrap any top-level wrapper directories (non-game-dir names).
	# Some archives have a mix: a named wrapper dir (e.g. "ChaosUT2/") alongside
	# known game dirs (e.g. "System/"). Each unknown dir is merged up to staging root.
	# This handles both the single-wrapper case and mixed cases like ChaosUT2.
	local entry dname
	for entry in "${staging}"/*/
	do
		[[ -d "${entry}" ]] || continue
		dname="${entry%/}"
		dname="${dname##*/}"
		case "${dname,,}" in
			maps|system|system64|systemarm64|textures|music|sounds|animations|staticmeshes|help|manual|web|forcefeedback|karmadata|benchmark|speech)
				;; # Known game directory — keep as-is
			*)
				# Wrapper directory — merge contents up to staging root
				local tmp="${staging}/.unwrap_${dname}"
				mv "${entry}" "${tmp}"
				cp -rf "${tmp}/." "${staging}/"
				rm -rf "${tmp}"
				;;
		esac
	done

	# Copy staged files to final destination
	ensure_dir "${dest}"
	cp -rf "${staging}/." "${dest}/"
	rm -rf "${staging}"

	log_success "Installed: ${name}"
	return 0
}
