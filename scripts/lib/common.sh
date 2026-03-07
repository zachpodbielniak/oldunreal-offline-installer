#!/usr/bin/env bash
# common.sh - Shared utility functions for OldUnreal preservation scripts
# SPDX-License-Identifier: AGPL-3.0-or-later

# Guard against double-sourcing
[[ -n "${_LIB_COMMON_LOADED:-}" ]] && return 0
_LIB_COMMON_LOADED=1

# -- Logging --

log_info () {
	printf '[INFO] %s\n' "$*"
}

log_error () {
	printf '[ERROR] %s\n' "$*" >&2
}

log_step () {
	printf '  -> %s\n' "$*"
}

log_success () {
	printf '  [OK] %s\n' "$*"
}

log_fatal () {
	printf '[FATAL] %s\n' "$*" >&2
	exit 1
}

# -- Dependency Checking --

# check_dep <command> [package_hint]
# Verifies a command is available in PATH; fatal if missing.
check_dep () {
	local cmd="${1}"
	local hint="${2:-${cmd}}"

	if ! command -v "${cmd}" &>/dev/null
	then
		log_fatal "'${cmd}' is required but not found. Install it (package: ${hint})."
	fi
}

# check_dep_any <cmd1> <cmd2> ...
# Returns 0 and prints the first found command. Fatal if none found.
check_dep_any () {
	local cmd
	for cmd in "$@"
	do
		if command -v "${cmd}" &>/dev/null
		then
			echo "${cmd}"
			return 0
		fi
	done
	log_fatal "None of the following commands found: $*"
}

# -- Filesystem --

# ensure_dir <path>
# Creates a directory (and parents) if it doesn't exist.
ensure_dir () {
	local dir="${1}"
	if [[ ! -d "${dir}" ]]
	then
		mkdir -p "${dir}" || log_fatal "Failed to create directory: ${dir}"
	fi
}

# -- User Interaction --

# prompt_yesno <question>
# Prompts the user with a yes/no question. Returns 0 for yes, 1 for no.
prompt_yesno () {
	local question="${1}"
	local answer

	while true
	do
		printf '%s [y/n]: ' "${question}"
		read -r answer
		case "${answer}" in
			[Yy]|[Yy][Ee][Ss])
				return 0
				;;
			[Nn]|[Nn][Oo])
				return 1
				;;
			*)
				echo "Please answer y or n."
				;;
		esac
	done
}

# -- License --

print_license () {
	cat <<'EOF'
This program is free software: you can redistribute it and/or modify
it under the terms of the GNU Affero General Public License as published
by the Free Software Foundation, either version 3 of the License, or
(at your option) any later version.

This program is distributed in the hope that it will be useful,
but WITHOUT ANY WARRANTY; without even the implied warranty of
MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
GNU Affero General Public License for more details.

You should have received a copy of the GNU Affero General Public License
along with this program. If not, see <https://www.gnu.org/licenses/>.
EOF
}

# -- Architecture Detection --

# detect_arch
# Prints the architecture suffix used by OldUnreal patches.
detect_arch () {
	local arch
	arch="$(uname -m)"

	case "${arch}" in
		x86_64|amd64)
			echo "x86_64"
			;;
		aarch64)
			echo "aarch64"
			;;
		*)
			log_error "Unsupported architecture: ${arch}"
			echo "unsupported"
			;;
	esac
}

# detect_7z
# Finds 7z or 7zz binary, prints its name. Fatal if neither found.
detect_7z () {
	check_dep_any 7z 7zz
}

# -- XDG Desktop Entry --

# create_desktop_entry <file_path> <name> <exec_path> <icon_path> [keywords]
# Writes an XDG .desktop file for the game.
create_desktop_entry () {
	local file_path="${1}"
	local name="${2}"
	local exec_path="${3}"
	local icon_path="${4}"
	local keywords="${5:-}"

	local dir="${file_path%/*}"
	ensure_dir "${dir}"

	{
		echo "[Desktop Entry]"
		echo "Name=${name}"
		if [[ -n "${keywords}" ]]
		then
			echo "Keywords=${keywords}"
		fi
		echo "Exec=\"${exec_path}\""
		echo "Icon=${icon_path}"
		echo "Terminal=false"
		echo "Type=Application"
		echo "Categories=Game;"
	} > "${file_path}"

	log_success "Created: ${file_path}"
}
