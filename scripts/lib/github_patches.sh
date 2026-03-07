#!/usr/bin/env bash
# github_patches.sh - GitHub releases API interaction for OldUnreal preservation scripts
# SPDX-License-Identifier: AGPL-3.0-or-later

[[ -n "${_LIB_GITHUB_PATCHES_LOADED:-}" ]] && return 0
_LIB_GITHUB_PATCHES_LOADED=1

# fetch_releases_json <api_url> <output_json_path>
# Fetches GitHub releases JSON and saves it to a file.
# Supports GITHUB_TOKEN / GH_TOKEN env vars for authenticated requests.
fetch_releases_json () {
	local api_url="${1}"
	local output_path="${2}"

	local token="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
	local auth_args=()

	log_step "Fetching release metadata from: ${api_url}"

	if command -v curl &>/dev/null
	then
		if [[ -n "${token}" ]]
		then
			auth_args=(-H "Authorization: token ${token}")
		fi
		curl -fsSL "${auth_args[@]}" \
			-H "Accept: application/vnd.github+json" \
			-o "${output_path}" \
			"${api_url}" || {
			log_error "Failed to fetch releases from ${api_url}"
			return 1
		}
	elif command -v wget &>/dev/null
	then
		if [[ -n "${token}" ]]
		then
			auth_args=(--header="Authorization: token ${token}")
		fi
		wget -q "${auth_args[@]}" \
			--header="Accept: application/vnd.github+json" \
			-O "${output_path}" \
			"${api_url}" || {
			log_error "Failed to fetch releases from ${api_url}"
			return 1
		}
	else
		log_fatal "Need curl or wget to fetch GitHub releases"
	fi

	log_success "Saved release metadata to ${output_path##*/}"
	return 0
}

# extract_patch_assets <json_path> <filter_suffix>
# Parses saved GitHub releases JSON, outputs lines of: filename|download_url|size
# Handles both single-release objects and arrays of releases (uses first release).
extract_patch_assets () {
	local json_path="${1}"
	local filter_suffix="${2}"

	local jq_cmd
	jq_cmd="$(command -v jq 2>/dev/null || command -v yq 2>/dev/null || true)"

	if [[ -z "${jq_cmd}" ]]
	then
		log_fatal "Need jq or yq to parse GitHub releases JSON"
	fi

	# Determine if the JSON is an array or single object
	local is_array
	is_array="$("${jq_cmd}" -r 'if (. | type) == "array" then "yes" else "no" end' < "${json_path}")"

	local assets_filter
	if [[ "${is_array}" == "yes" ]]
	then
		assets_filter=".[0].assets[]"
	else
		assets_filter=".assets[]"
	fi

	# Filter assets by suffix (case-insensitive) and output filename|url|size
	local filter_lower
	filter_lower="$(echo "${filter_suffix}" | tr '[:upper:]' '[:lower:]')"

	"${jq_cmd}" -r \
		"${assets_filter} | select(.browser_download_url | ascii_downcase | contains(\"${filter_lower}\")) | \"\(.name)|\(.browser_download_url)|\(.size)\"" \
		< "${json_path}" 2>/dev/null || true
}

# download_all_patches <json_path> <output_dir> <filter1> [filter2] ...
# Downloads all patch assets matching any of the given filter suffixes.
# Saves files to output_dir. Skips files that already exist with correct size.
download_all_patches () {
	local json_path="${1}"
	local output_dir="${2}"
	shift 2

	ensure_dir "${output_dir}"

	local filter
	local downloaded=0

	for filter in "$@"
	do
		local line
		while IFS= read -r line
		do
			[[ -z "${line}" ]] && continue

			local filename url size
			filename="${line%%|*}"
			local remainder="${line#*|}"
			url="${remainder%%|*}"
			size="${remainder#*|}"

			local output_path="${output_dir}/${filename}"

			# Skip if file exists with correct size
			if [[ -f "${output_path}" ]]
			then
				local actual_size
				actual_size="$(stat --format=%s "${output_path}" 2>/dev/null || echo 0)"
				if [[ "${actual_size}" == "${size}" ]]
				then
					log_success "Patch already exists: ${filename}"
					downloaded=$((downloaded + 1))
					continue
				fi
			fi

			# Download the patch (no checksum available from GitHub metadata,
			# but the download URL is trusted)
			download_file "${url}" "${output_path}" || {
				log_error "Failed to download patch: ${filename}"
				continue
			}

			downloaded=$((downloaded + 1))
		done <<< "$(extract_patch_assets "${json_path}" "${filter}")"
	done

	if [[ "${downloaded}" -eq 0 ]]
	then
		log_error "No patches found matching filters: $*"
		return 1
	fi

	log_success "Downloaded ${downloaded} patch file(s)"
	return 0
}
