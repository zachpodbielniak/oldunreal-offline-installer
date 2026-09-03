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

# -- XDG Directories --

# xdg_data_home
# Prints the user's XDG data directory.
xdg_data_home () {
	echo "${XDG_DATA_HOME:-${HOME}/.local/share}"
}

# xdg_applications_dir
# Prints the directory application menu entries belong in.
xdg_applications_dir () {
	echo "$(xdg_data_home)/applications"
}

# xdg_desktop_dir
# Prints the user's desktop directory. xdg-user-dir falls back to $HOME when
# the desktop directory is disabled, which is never a place to drop shortcuts,
# so that answer is rejected in favour of the conventional path.
xdg_desktop_dir () {
	local dir=""

	if command -v xdg-user-dir &>/dev/null
	then
		dir="$(xdg-user-dir DESKTOP 2>/dev/null)"
	fi

	if [[ -z "${dir}" ]] || [[ "${dir}" == "${HOME}" ]] || [[ "${dir}" == "${HOME}/" ]]
	then
		dir="${HOME}/Desktop"
	fi

	echo "${dir}"
}

# -- Icons --

# detect_magick
# Prints the available ImageMagick command ("magick" for v7, "convert" for v6).
# Returns 1 without printing when ImageMagick is not installed.
detect_magick () {
	local cmd
	for cmd in magick convert
	do
		if command -v "${cmd}" &>/dev/null
		then
			echo "${cmd}"
			return 0
		fi
	done
	return 1
}

# _magick_identify <magick_cmd> <args...>
# Runs identify with whichever ImageMagick generation is installed.
_magick_identify () {
	local magick_cmd="${1}"
	shift

	if [[ "${magick_cmd}" == "magick" ]]
	then
		magick identify "$@"
	else
		identify "$@"
	fi
}

# _icon_best_frame <magick_cmd> <image>
# Prints the index of the best frame in an image. A Windows .ico packs several
# sizes and colour depths into one file -- the game icons ship 16-colour and
# truecolour copies of the same 48x48 artwork -- so frames are ranked by pixel
# size, then bit depth, then colour count.
_icon_best_frame () {
	local magick_cmd="${1}"
	local src="${2}"

	_magick_identify "${magick_cmd}" -format '%p %[fx:max(w,h)] %z %k\n' "${src}" 2>/dev/null \
		| sort -k2nr -k3nr -k4nr \
		| head -1 \
		| cut -d' ' -f1
}

# install_game_icon <source_image> <icon_name>
# Renders <source_image> into the user's hicolor icon theme as <icon_name>.png,
# at every standard size the source can fill without being upscaled, and prints
# the icon name for a desktop entry's Icon= key.
#
# Non-square artwork is padded to a square with transparency rather than
# stretched. Without ImageMagick the source path is printed instead: desktop
# environments generally render a .ico by absolute path, it just cannot be
# resized or themed.
install_game_icon () {
	local src="${1}"
	local icon_name="${2}"

	[[ -f "${src}" ]] || return 1

	local magick_cmd
	if ! magick_cmd="$(detect_magick)"
	then
		echo "${src}"
		return 0
	fi

	local frame
	frame="$(_icon_best_frame "${magick_cmd}" "${src}")"
	[[ "${frame}" =~ ^[0-9]+$ ]] || frame=0

	local max_dim
	max_dim="$(_magick_identify "${magick_cmd}" -format '%[fx:max(w,h)]' "${src}[${frame}]" 2>/dev/null)"
	[[ "${max_dim}" =~ ^[0-9]+$ ]] || max_dim=0

	local base_dir
	base_dir="$(xdg_data_home)/icons/hicolor"

	local size icon_dir
	local wrote="no"

	for size in 256 128 64 48 32
	do
		# Never upscale; a blurry large icon looks worse than a small sharp one.
		(( size > max_dim )) && continue

		icon_dir="${base_dir}/${size}x${size}/apps"
		ensure_dir "${icon_dir}"

		if "${magick_cmd}" -quiet "${src}[${frame}]" \
			-background none -alpha set \
			-resize "${size}x${size}" \
			-gravity center -extent "${size}x${size}" \
			"PNG32:${icon_dir}/${icon_name}.png" 2>/dev/null
		then
			wrote="yes"
		fi
	done

	# Artwork smaller than every standard size still deserves one entry.
	if [[ "${wrote}" == "no" ]]
	then
		icon_dir="${base_dir}/32x32/apps"
		ensure_dir "${icon_dir}"

		if ! "${magick_cmd}" -quiet "${src}[${frame}]" \
			-background none -alpha set \
			-resize 32x32 \
			-gravity center -extent 32x32 \
			"PNG32:${icon_dir}/${icon_name}.png" 2>/dev/null
		then
			echo "${src}"
			return 0
		fi
	fi

	if command -v gtk-update-icon-cache &>/dev/null && [[ -f "${base_dir}/index.theme" ]]
	then
		gtk-update-icon-cache -q -t -f "${base_dir}" 2>/dev/null || true
	fi

	echo "${icon_name}"
}

# resolve_desktop_icon <icon_name> <candidate_image...>
# Installs the first candidate image that exists as a themed icon and prints
# the resulting Icon= value. Prints nothing and returns 1 when no candidate is
# present, which leaves the caller free to write an entry without an icon.
resolve_desktop_icon () {
	local icon_name="${1}"
	shift

	local candidate
	for candidate in "$@"
	do
		if [[ -f "${candidate}" ]]
		then
			install_game_icon "${candidate}" "${icon_name}" && return 0
		fi
	done

	return 1
}

# -- XDG Desktop Entry --

# create_desktop_entry <options>
#   --file <path>        Destination .desktop path (required)
#   --name <name>        Application name (required)
#   --exec <path>        Absolute path to the game binary (required)
#   --icon <icon>        Icon theme name or absolute image path
#   --comment <text>     Description shown as a tooltip
#   --keywords <list>    Semicolon-terminated search keywords
#   --wmclass <class>    WM_CLASS / Wayland app id, so the running window is
#                        matched to this entry by the shell
#   --categories <list>  Semicolon-terminated categories
#
# Writes an XDG desktop entry, makes it executable (required for shortcuts
# dropped on the desktop), marks it trusted when it lands in the desktop
# directory, and refreshes the application database.
create_desktop_entry () {
	local file_path="" name="" exec_path="" icon="" comment="" keywords="" wmclass=""
	local categories="Game;ActionGame;"

	while [[ $# -gt 0 ]]
	do
		case "${1}" in
			--file)       file_path="${2}"; shift ;;
			--name)       name="${2}"; shift ;;
			--exec)       exec_path="${2}"; shift ;;
			--icon)       icon="${2}"; shift ;;
			--comment)    comment="${2}"; shift ;;
			--keywords)   keywords="${2}"; shift ;;
			--wmclass)    wmclass="${2}"; shift ;;
			--categories) categories="${2}"; shift ;;
			*)
				log_error "create_desktop_entry: unknown option '${1}'"
				return 1
				;;
		esac
		shift
	done

	if [[ -z "${file_path}" ]] || [[ -z "${name}" ]] || [[ -z "${exec_path}" ]]
	then
		log_error "create_desktop_entry: --file, --name and --exec are required"
		return 1
	fi

	if [[ ! -x "${exec_path}" ]]
	then
		log_error "Game binary not found or not executable: ${exec_path}"
		log_error "Writing the entry anyway; it will not launch until that is fixed."
	fi

	local dir="${file_path%/*}"
	ensure_dir "${dir}"

	{
		echo "[Desktop Entry]"
		echo "Type=Application"
		echo "Version=1.0"
		echo "Name=${name}"
		[[ -n "${comment}" ]]  && echo "Comment=${comment}"
		echo "Exec=\"${exec_path}\""
		[[ -n "${icon}" ]]     && echo "Icon=${icon}"
		[[ -n "${keywords}" ]] && echo "Keywords=${keywords}"
		[[ -n "${wmclass}" ]]  && echo "StartupWMClass=${wmclass}"
		echo "Terminal=false"
		echo "StartupNotify=false"
		echo "Categories=${categories}"
	} > "${file_path}" || {
		log_error "Failed to write desktop entry: ${file_path}"
		return 1
	}

	# Executable is what lets file managers offer to launch a desktop shortcut
	# instead of showing it as a text file.
	chmod +x "${file_path}"

	# GNOME additionally refuses to launch a desktop shortcut until it is
	# marked trusted.
	if [[ "${dir}" == "$(xdg_desktop_dir)" ]] && command -v gio &>/dev/null
	then
		gio set "${file_path}" metadata::trusted true &>/dev/null || true
	fi

	if [[ "${dir}" == "$(xdg_applications_dir)" ]] && command -v update-desktop-database &>/dev/null
	then
		update-desktop-database "${dir}" &>/dev/null || true
	fi

	if command -v desktop-file-validate &>/dev/null
	then
		local validation
		if ! validation="$(desktop-file-validate "${file_path}" 2>&1)"
		then
			log_error "Desktop entry failed validation: ${validation}"
		fi
	fi

	log_success "Created: ${file_path}"
}
