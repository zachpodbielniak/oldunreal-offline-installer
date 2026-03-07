#!/usr/bin/env bash
# download.sh - Download and verification functions for OldUnreal preservation scripts
# SPDX-License-Identifier: AGPL-3.0-or-later

[[ -n "${_LIB_DOWNLOAD_LOADED:-}" ]] && return 0
_LIB_DOWNLOAD_LOADED=1

# -- SHA256 --

# compute_sha256 <file_path>
# Prints the SHA256 hex digest of a file.
compute_sha256 () {
	local file_path="${1}"

	if command -v sha256sum &>/dev/null
	then
		sha256sum "${file_path}" | awk '{print $1}'
	elif command -v shasum &>/dev/null
	then
		shasum -a 256 "${file_path}" | awk '{print $1}'
	else
		log_fatal "No sha256sum or shasum found"
	fi
}

# verify_file <file_path> <expected_sha256> [expected_size]
# Returns 0 if the file matches the expected checksum (and optionally size).
# expected_sha256 can be ';;'-separated for multiple valid hashes.
verify_file () {
	local file_path="${1}"
	local expected_sha256="${2}"
	local expected_size="${3:-}"

	if [[ ! -f "${file_path}" ]]
	then
		return 1
	fi

	# Check size first (fast)
	if [[ -n "${expected_size}" ]]
	then
		local actual_size
		actual_size="$(stat --format=%s "${file_path}" 2>/dev/null)" || return 1

		# If multiple valid sizes separated by ;;, check each
		local valid_size_found=0
		local size
		while IFS= read -r size
		do
			if [[ "${actual_size}" == "${size}" ]]
			then
				valid_size_found=1
				break
			fi
		done <<< "${expected_size//;;/$'\n'}"

		if [[ "${valid_size_found}" -eq 0 ]]
		then
			return 1
		fi
	fi

	# Check hash
	local actual_hash
	actual_hash="$(compute_sha256 "${file_path}")"

	local hash
	while IFS= read -r hash
	do
		if [[ "${actual_hash}" == "${hash}" ]]
		then
			return 0
		fi
	done <<< "${expected_sha256//;;/$'\n'}"

	return 1
}

# file_already_valid <file_path> <expected_sha256> [expected_size]
# Returns 0 if file exists and passes verification. Logs status.
file_already_valid () {
	local file_path="${1}"
	local expected_sha256="${2}"
	local expected_size="${3:-}"

	if [[ ! -f "${file_path}" ]]
	then
		return 1
	fi

	log_step "Verifying existing file: ${file_path##*/}"
	if verify_file "${file_path}" "${expected_sha256}" "${expected_size}"
	then
		log_success "File already exists and checksum matches: ${file_path##*/}"
		return 0
	fi

	log_step "Existing file failed verification, will re-download"
	return 1
}

# -- Downloading --

# _detect_downloader
# Prints the best available download tool name.
_detect_downloader () {
	if command -v aria2c &>/dev/null
	then
		echo "aria2c"
	elif command -v curl &>/dev/null
	then
		echo "curl"
	elif command -v wget2 &>/dev/null
	then
		echo "wget2"
	elif command -v wget &>/dev/null
	then
		echo "wget"
	else
		log_fatal "No download tool found (need curl, wget, or aria2c)"
	fi
}

# download_file <url> <output_path>
# Downloads a single file. Returns 0 on success.
download_file () {
	local url="${1}"
	local output_path="${2}"

	local tool
	tool="$(_detect_downloader)"
	local output_dir
	output_dir="$(dirname "${output_path}")"
	local output_name
	output_name="$(basename "${output_path}")"

	ensure_dir "${output_dir}"

	log_step "Downloading ${output_name} via ${tool}"

	local auth_header=""
	local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"

	# Add auth for github.com URLs
	if [[ "${url}" == *"github.com"* ]] && [[ -n "${token}" ]]
	then
		auth_header="Authorization: token ${token}"
	fi

	case "${tool}" in
		aria2c)
			local aria_args=(
				--no-conf=true
				--allow-overwrite=true
				--remove-control-file=true
				--daemon=false
				--console-log-level=warn
				--summary-interval=0
				-d "${output_dir}"
				-o "${output_name}"
			)
			if [[ -n "${auth_header}" ]]
			then
				aria_args+=(--header="${auth_header}")
			fi
			aria2c "${aria_args[@]}" "${url}" || return 1
			;;
		curl)
			local curl_args=(
				-fSL
				--progress-bar
				-o "${output_path}"
			)
			if [[ -n "${auth_header}" ]]
			then
				curl_args+=(-H "${auth_header}")
			fi
			curl "${curl_args[@]}" "${url}" || return 1
			;;
		wget2)
			local wget_args=(
				-q --show-progress
				-O "${output_path}"
			)
			if [[ -n "${auth_header}" ]]
			then
				wget_args+=(--header="${auth_header}")
			fi
			wget2 "${wget_args[@]}" "${url}" || return 1
			;;
		wget)
			local wget_args=(
				-q --show-progress
				-O "${output_path}"
			)
			if [[ -n "${auth_header}" ]]
			then
				wget_args+=(--header="${auth_header}")
			fi
			wget "${wget_args[@]}" "${url}" || return 1
			;;
	esac

	return 0
}

# download_with_mirrors <output_path> <expected_sha256> <expected_size> <url1> [url2] ...
# Tries each mirror URL until download succeeds and verification passes.
# expected_sha256 and expected_size can be ';;'-separated for multiple valid values.
download_with_mirrors () {
	local output_path="${1}"
	local expected_sha256="${2}"
	local expected_size="${3}"
	shift 3

	# Check if file already exists and is valid
	if file_already_valid "${output_path}" "${expected_sha256}" "${expected_size}"
	then
		return 0
	fi

	local url
	for url in "$@"
	do
		log_step "Trying mirror: ${url}"
		if download_file "${url}" "${output_path}"
		then
			# Verify if we have a checksum
			if [[ -n "${expected_sha256}" ]]
			then
				log_step "Verifying download checksum..."
				if verify_file "${output_path}" "${expected_sha256}" "${expected_size}"
				then
					log_success "Download verified: ${output_path##*/}"
					return 0
				else
					log_error "Checksum mismatch from ${url}, trying next mirror"
					rm -f "${output_path}"
					continue
				fi
			fi
			# No checksum to verify, trust the download
			log_success "Downloaded: ${output_path##*/}"
			return 0
		fi
		log_error "Download failed from ${url}, trying next mirror"
	done

	log_fatal "All mirrors failed for ${output_path##*/}"
}

# -- Checksum Manifest --

# generate_checksums <directory>
# Creates a SHA256SUMS file in the given directory for all files in it (recursive).
generate_checksums () {
	local dir="${1}"
	local checksums_file="${dir}/SHA256SUMS"
	local tmpfile
	tmpfile="$(mktemp)"

	{
		echo "# SHA256SUMS - Generated $(date -u '+%Y-%m-%d %H:%M:%S UTC')"
		echo "# OldUnreal Game Asset Preservation Archive"
		echo "#"
	} > "${tmpfile}"

	# Find all files except SHA256SUMS itself
	while IFS= read -r -d '' file
	do
		local relpath="${file#"${dir}/"}"
		local hash
		hash="$(compute_sha256 "${file}")"
		printf '%s  %s\n' "${hash}" "${relpath}" >> "${tmpfile}"
	done < <(find "${dir}" -type f ! -name 'SHA256SUMS' -print0 | sort -z)

	mv "${tmpfile}" "${checksums_file}"
	log_success "Generated ${checksums_file}"
}
