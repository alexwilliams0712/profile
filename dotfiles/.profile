# Login shell paths shared by Bash and Zsh.
if [ -n "${BASH_VERSION:-}" ] && [ -f "$HOME/.bashrc" ]; then
	# shellcheck disable=SC1091
	. "$HOME/.bashrc"
fi

_profile_path=${PATH:-}
for _profile_bin in bin .local/bin .cargo/bin; do
	if [ -d "$HOME/$_profile_bin" ]; then
		_profile_path="$HOME/$_profile_bin${_profile_path:+:$_profile_path}"
	fi
done

# Keep the first occurrence of each non-empty PATH entry.
_profile_unique_path=
while [ -n "$_profile_path" ]; do
	_profile_entry=${_profile_path%%:*}
	case $_profile_path in
	*:*) _profile_path=${_profile_path#*:} ;;
	*) _profile_path= ;;
	esac
	[ -n "$_profile_entry" ] || continue
	case :$_profile_unique_path: in
	*:"$_profile_entry":*) ;;
	*) _profile_unique_path=${_profile_unique_path:+$_profile_unique_path:}$_profile_entry ;;
	esac
done
export PATH="$_profile_unique_path"
unset _profile_bin _profile_path _profile_unique_path _profile_entry
