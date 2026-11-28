export CODE_ROOT=$HOME/CODE

# Allow modification without restarting terminal
alias refresh='source ~/.bashrc'
alias reload='refresh'

# Make grep always show color and enable extended regex.
# NOTE: deliberately NOT aliased to rg — rg has different recursion/regex/flag
# semantics, and the alias was being baked into every function below that calls
# bare `grep` (alias expansion happens at function-definition time). Use `rg`
# explicitly when you want ripgrep.
alias grep='grep --color=auto -E'

##
# LS ALIASES
##
if command -v lsd >/dev/null 2>&1; then
	alias ls='lsd -F'
else
	alias ls='ls --color=auto'
fi
alias l='ls -c'                # show most recent files first
alias la='ls -A'               # show all (including '.files', exluding ./ and ../)
alias ll='ls -lAh'             # show all as a list sorted alphabetically
alias llf='ll | grep -vE "^d"' # ll files only
alias lt='ls -lArth'           # show all as a list sorted by reversed modification time

##
# FD ALIASES
##
if command -v fdfind >/dev/null 2>&1; then
	alias fd='fdfind'
fi

##
# CAT ALIASES
##
if command -v batcat >/dev/null 2>&1; then
	alias bat='batcat'
fi

##
# DF ALIASES
##
if command -v duf >/dev/null 2>&1; then
	alias df='duf'
fi

##
# WATCH ALIASES
##
if command -v viddy >/dev/null 2>&1; then
	alias watch='viddy'
fi

##
# CD ALIASES
##
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
alias bk='cd $OLDPWD'
alias ppath='IFS=:; for i in $PATH; do echo $i; done; unset IFS'

print_function_name() {
	log "\033[1;36mExecuting function: ${FUNCNAME[1]}\033[0m"
}

alias ubuntu='lsb_release -a'

function log() {
	echo -e "$(date '+%Y-%m-%d %H:%M:%S.%3N') - $1"
}

# Grep and Tail fix logs easily by placing a separator bewtween fields
function grepcfix() {
	\grep --color=always $@ | sed 's/\x1/|/g'
}

function tailfix() {
	\tail -f $@ | sed 's/\x1/|/g'
}

function unlock() {
	if [ "$#" -ne 1 ]; then
		echo "Usage: unlock machine"
		return 1
	fi

	ssh "$1" 'sudo -n /usr/bin/loginctl unlock-sessions'
}

ssh_current() {
	local remote_dir
	if [[ $PWD == "$HOME" || $PWD == "$HOME/"* ]]; then
		printf -v remote_dir '"$HOME"%q' "${PWD#"$HOME"}"
	else
		printf -v remote_dir %q "$PWD"
	fi
	ssh -t "$1" "cd -- $remote_dir && exec \"\${SHELL:-bash}\" -l"
}

function scp_mirror() {
	# Usage
	# $ scp_mirror alex-home ~/.netrc ~/vpn/ ~/.aws ~/.personal ~/.packagr_details
	#
	# Files: copied verbatim, perms/mtimes preserved (scp -p).
	# Directories (trailing slash): contents mirrored via a remote tar pipe, so
	#   dotfiles inside are included and re-runs do NOT nest (~/vpn/vpn/...).
	if [ $# -lt 2 ]; then
		echo "Usage: scp_mirror remote_host path1 [path2 ...]"
		return 1
	fi

	local host="$1"
	shift
	local remote_home
	remote_home=$(ssh "$host" 'echo $HOME') || {
		echo "Failed to get remote home directory"
		return 1
	}

	for path in "$@"; do
		# Bash expands ~ before the function sees it, so all paths arrive as
		# absolute (e.g. /home/user/.netrc or /Users/user/.netrc).
		# Strip the local $HOME prefix to get the relative portion, then
		# reconstruct absolute paths for both sides.
		local local_path="${path/#\~/$HOME}"
		local rel_path="${local_path#$HOME/}"
		local remote_path="$remote_home/$rel_path"

		if [[ "$path" == */ ]]; then
			# Directory mirror: strip trailing slash, tar-pipe contents in.
			local local_dir="${local_path%/}"
			local remote_dir="${remote_path%/}"
			local rel_dir="${rel_path%/}"
			mkdir -p "$local_dir"
			echo "Mirroring contents of $host:$remote_dir/ to $local_dir/"
			ssh "$host" "tar -C \"$remote_home\" -cf - \"$rel_dir\"" |
				tar -C "$HOME" -xf -
		else
			mkdir -p "$(dirname "$local_path")"
			echo "Copying $host:$remote_path to $local_path"
			scp -rp "$host:$remote_path" "$local_path"
		fi
	done
}

function murder() {
	print_function_name
	if [ "$#" -eq 0 ]; then
		echo "Error: Please provide at least one process name."
		return 1
	fi
	sudo -v

	for target_process in "$@"; do
		# Count matching processes before SIGTERM (case-insensitive)
		initial_count=$(pgrep -fi "$target_process" | wc -l)
		if [ "$initial_count" -eq 0 ]; then
			log "No matching processes found for $target_process."
			continue
		fi

		log "$target_process - Attempting graceful shutdown (SIGTERM) of $initial_count processes"
		sudo pkill -15 -fi "$target_process" 2>/dev/null

		# Wait for processes to terminate
		sleep 2

		# Count remaining
		remaining_count=$(pgrep -fi "$target_process" | wc -l)
		killed_count=$((initial_count - remaining_count))

		if [ "$remaining_count" -gt 0 ]; then
			log "$target_process - $killed_count terminated with SIGTERM, $remaining_count remaining. Forcing shutdown (SIGKILL)"
			sudo pkill -9 -fi "$target_process" 2>/dev/null
			sleep 1
			final_remaining=$(pgrep -fi "$target_process" | wc -l)
			force_killed=$((remaining_count - final_remaining))
			log "$target_process - $force_killed forcibly killed with SIGKILL. $final_remaining may still remain."
		else
			log "$target_process - All $initial_count processes terminated gracefully with SIGTERM."
		fi
	done
}

kill_on_port() {
	if [ -z "$1" ]; then
		log "Please provide a port number."
		return 1
	fi

	PORT=$1
	# Find the PID of the process using the port
	PID=$(lsof -t -i:"$PORT")

	if [ -z "$PID" ]; then
		log "No process found running on port $PORT."
	else
		# Kill the process
		kill -9 $PID
		log "Killed process $PID running on port $PORT."
	fi
}

alias youdosser='find . -type f -exec dos2unix {} \;'

clean_broken_repos() {
	local update_output
	local repo_urls=()

	# Capture apt update output
	update_output=$(sudo apt update 2>&1)
	echo "$update_output"

	# Extract repository URLs that have missing Release files
	while IFS= read -r line; do
		if [[ $line =~ "does not have a Release file" ]]; then
			# Extract the repository URL from the previous error line
			local prev_line=$(echo "$update_output" | grep -B1 "does not have a Release file" | grep "Error:" | tail -1)
			if [[ $prev_line =~ https?://[^[:space:]]+ ]]; then
				local repo_url="${BASH_REMATCH[0]}"
				repo_urls+=("$repo_url")
			fi
		fi
	done <<<"$update_output"

	# Auto-remove .list files for broken repositories
	if [ ${#repo_urls[@]} -gt 0 ]; then
		echo -e "\n🔍 Found ${#repo_urls[@]} broken repository(ies). Auto-removing corresponding .list files..."

		for repo_url in "${repo_urls[@]}"; do
			echo "Processing: $repo_url"

			# Extract domain/path components for matching
			local domain=$(echo "$repo_url" | sed 's|https\?://||' | cut -d'/' -f1)

			# Find matching .list files
			local list_files=$(find /etc/apt/sources.list.d/ -name "*.list" -exec grep -l "$domain" {} \; 2>/dev/null)

			if [ -n "$list_files" ]; then
				echo "Found and removing matching .list file(s):"
				echo "$list_files" | while read -r file; do
					echo "  📁 $file"
					sudo rm "$file"
					echo "  ✅ Removed: $file"
				done
			else
				echo "  ❌ No matching .list file found for $domain"
			fi
		done

		echo -e "\n🔄 Running apt update again..."
		sudo apt update
	else
		echo -e "\n✅ No broken repositories found."
	fi
}

with_package_lock_retry() {
	local output started=$SECONDS status holder
	local -a statuses
	output=$(mktemp) || return 1
	while true; do
		if "$@" 2>&1 | tee "$output"; then
			statuses=("${PIPESTATUS[@]}")
		else
			statuses=("${PIPESTATUS[@]}")
		fi
		status=${statuses[0]}
		if ((statuses[1] != 0)); then
			rm -f "$output"
			return "${statuses[1]}"
		fi
		if ((status == 0 || SECONDS - started >= 300)) ||
			! command grep -Eq 'Could not get lock .*([Rr]esource temporarily unavailable|held by process)|Unable to acquire .*lock.*another process|dpkg: error: .*lock.*(locked by|another process)' "$output"; then
			rm -f "$output"
			return "$status"
		fi
		# A dropped SSH session can leave apt suspended; it never releases the lock.
		holder=$(command grep -Eo 'held by process [0-9]+' "$output" | tail -n 1)
		holder=${holder##* }
		if [ -n "$holder" ] && [[ "$(ps -o stat= -p "$holder" 2>/dev/null)" == *T* ]]; then
			printf 'Stopped process %s holds the package lock. End it with "sudo kill -KILL %s", then rerun setup.\n' "$holder" "$holder" >&2
			rm -f "$output"
			return "$status"
		fi
		printf 'Package manager is busy; retrying in 5 seconds.\n' >&2
		sleep 5
	done
}

# Output passes through tee, so debconf and conffile prompts would hang unseen.
# Take package defaults and keep locally changed configuration files.
apt_get() {
	# apt update does not honour the dpkg lock timeout.
	with_package_lock_retry sudo env LC_ALL=C DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=5 \
		-o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold "$@"
}

dpkg_configure_pending() {
	with_package_lock_retry sudo env LC_ALL=C DEBIAN_FRONTEND=noninteractive dpkg --force-confdef --force-confold --configure -a
}

function apt_upgrader() {
	print_function_name
	dpkg_configure_pending || return
	apt_get update || return
	apt_get full-upgrade -y || return
	apt_get autoremove -y
}

alias file_counter="find . -maxdepth 1 -type f | sed -n 's/..*\.//p' | sort | uniq -c"

# Counts files per extension in each subdirectory, from one find pass.
filecount_table() {
	local search_dir="${1:-.}"
	search_dir="${search_dir%/}"
	find "$search_dir" -mindepth 1 \( -type d -exec printf 'd\t%s\n' {} + \) -o \( -type f -exec printf 'f\t%s\n' {} + \) |
		sort |
		awk -F '\t' -v root="$search_dir" '
			$1 == "d" { dirs[++dir_count] = $2; next }
			{
				base = $2
				sub(/.*\//, "", base)
				if (!match(base, /\.[^.]+$/)) next
				ext = tolower(substr(base, RSTART + 1))
				parent = substr($2, 1, length($2) - length(base) - 1)
				count[parent, ext]++
				if (!(ext in seen)) { seen[ext] = 1; exts[++ext_count] = ext }
			}
			END {
				for (i = 2; i <= ext_count; i++)
					for (j = i; j > 1 && exts[j - 1] > exts[j]; j--) {
						tmp = exts[j]; exts[j] = exts[j - 1]; exts[j - 1] = tmp
					}
				width["dir"] = 9
				for (d = 1; d <= dir_count; d++) {
					names[d] = substr(dirs[d], length(root) + 2)
					if (length(names[d]) > width["dir"]) width["dir"] = length(names[d])
				}
				for (e = 1; e <= ext_count; e++) {
					width[exts[e]] = length(exts[e])
					for (d = 1; d <= dir_count; d++) {
						n = count[dirs[d], exts[e]] + 0
						if (length(n) > width[exts[e]]) width[exts[e]] = length(n)
					}
				}
				line = cell(width["dir"], "Directory")
				rule = "| " dashes(width["dir"]) " "
				for (e = 1; e <= ext_count; e++) {
					line = line cell(width[exts[e]], exts[e])
					rule = rule "| " dashes(width[exts[e]]) " "
				}
				print line "|"
				print rule "|"
				for (d = 1; d <= dir_count; d++) {
					line = cell(width["dir"], names[d])
					for (e = 1; e <= ext_count; e++)
						line = line cell(width[exts[e]], count[dirs[d], exts[e]] + 0)
					print line "|"
				}
			}
			function cell(w, value) { return sprintf("| %-" w "s ", value) }
			function dashes(n,   s) { s = ""; while (n-- > 0) s = s "-"; return s }
		'
}

# Rust
# Waits until fewer than PARALLEL_JOBS (default 8) background jobs are running.
_throttle_jobs() {
	while (($(jobs -rp | wc -l) >= ${PARALLEL_JOBS:-8})); do
		wait -n
	done
}

# Runs in a subshell so the background jobs print no job-control notices.
function carclean() (
	local directory removed_line amount index output_dir
	local failed=0 directory_width=9 amount_width=14
	local directories=() amounts=()
	output_dir="$(mktemp -d)" || return 1
	trap 'rm -rf "$output_dir"' EXIT

	for directory in "$PWD"/*/; do
		[ -f "$directory/Cargo.toml" ] || continue
		index=${#directories[@]}
		directories[index]="$(basename "${directory%/}")"
		# Without a target directory there is nothing to clean.
		[ -d "$directory/target" ] || continue

		_throttle_jobs
		(
			cd "$directory" && cargo clean >"$output_dir/$index.log" 2>&1
			echo "$?" >"$output_dir/$index.status"
		) &
	done
	wait

	for index in "${!directories[@]}"; do
		if [ ! -f "$output_dir/$index.status" ]; then
			amount="0 B"
		elif [ "$(<"$output_dir/$index.status")" != 0 ]; then
			amount="ERROR"
			failed=1
		else
			removed_line=$(\grep 'Removed ' "$output_dir/$index.log" | tail -n 1)
			if [[ "$removed_line" =~ ,[[:space:]]+([^[:space:]]+)[[:space:]]+total ]]; then
				amount="${BASH_REMATCH[1]}"
			elif [[ "$removed_line" =~ Removed[[:space:]]+0[[:space:]]+files? ]]; then
				amount="0 B"
			else
				amount="Unknown"
			fi
		fi

		amounts[index]="$amount"
		((${#directories[index]} > directory_width)) && directory_width=${#directories[index]}
		((${#amount} > amount_width)) && amount_width=${#amount}
	done

	printf '| %-*s | %-*s |\n' "$directory_width" "Directory" "$amount_width" "Amount cleaned"
	printf '|-%s-|-%s-|\n' "$(printf '%*s' "$directory_width" '' | tr ' ' '-')" "$(printf '%*s' "$amount_width" '' | tr ' ' '-')"
	for index in "${!directories[@]}"; do
		printf '| %-*s | %-*s |\n' "$directory_width" "${directories[index]}" "$amount_width" "${amounts[index]}"
	done

	for index in "${!directories[@]}"; do
		[ "${amounts[index]}" = "ERROR" ] || continue
		printf '\n%s:\n' "${directories[index]}"
		cat "$output_dir/$index.log"
	done

	return "$failed"
)

function clippy() {
	local current_toolchain=$(rustup show active-toolchain | cut -d '-' -f1)
	echo "Current toolchain: $current_toolchain"
	cargo +stable clippy --fix
	cargo +nightly fmt
	rustup default "$current_toolchain"
	echo "Switched back to $current_toolchain toolchain"
	git status
}

function diesel_setup() {
	# Load .env if it exists
	[[ -f .env ]] && export $(grep -v '^#' .env | xargs)

	# Check DATABASE_URL
	if [[ "$DATABASE_URL" == *"localhost"* ]]; then
		diesel migration redo && diesel database reset && cargo +nightly fmt
	else
		echo "🚫 DATABASE_URL does not contain 'localhost'. Aborting."
		return 1
	fi
}

# Python
function pypath() {
	export PYTHONPATH=$(pwd)/src:$(pwd)/tests:$PYTHONPATH
	# Deduplicate PYTHONPATH, preserving order (exact match, not substring)
	local -A seen
	local new=() p parts
	IFS=: read -ra parts <<<"$PYTHONPATH"
	for p in "${parts[@]}"; do
		if [ -n "$p" ] && [ -z "${seen[$p]:-}" ]; then
			seen["$p"]=1
			new+=("$p")
		fi
	done
	IFS=: PYTHONPATH="${new[*]}"
	export PYTHONPATH
	unset IFS
	printf '%s\n' "${new[@]}"
}

# Version comparison helpers (using sort -V)
_ver_gte() { [ "$(printf '%s\n%s' "$1" "$2" | sort -V | head -n1)" = "$2" ]; }
_ver_gt() { [ "$1" != "$2" ] && _ver_gte "$1" "$2"; }
_ver_lt() { ! _ver_gte "$1" "$2"; }
_ver_lte() { ! _ver_gt "$1" "$2"; }

# Check if version $1 satisfies requires-python spec $2 (e.g., ">=3.9,<3.13")
_check_requires_python() {
	local ver="$1" spec_str="$2" spec op spec_ver
	IFS=',' read -ra specs <<<"$spec_str"
	for spec in "${specs[@]}"; do
		spec="${spec// /}"
		[[ "$spec" =~ ^(>=|<=|!=|==|~=|>|<)(.+)$ ]] || continue
		op="${BASH_REMATCH[1]}" spec_ver="${BASH_REMATCH[2]}"
		case "$op" in
		">=") _ver_gte "$ver" "$spec_ver" || return 1 ;;
		">") _ver_gt "$ver" "$spec_ver" || return 1 ;;
		"<=") _ver_lte "$ver" "$spec_ver" || return 1 ;;
		"<") _ver_lt "$ver" "$spec_ver" || return 1 ;;
		"==") [[ "$spec_ver" == *".*" ]] && { [[ "$ver" == "${spec_ver%.*}"* ]] || return 1; } || { [ "$ver" = "$spec_ver" ] || return 1; } ;;
		"!=") [ "$ver" != "$spec_ver" ] || return 1 ;;
		"~=")
			_ver_gte "$ver" "$spec_ver" || return 1
			IFS='.' read -ra p <<<"$spec_ver"
			p[-2]=$((p[-2] + 1))
			_ver_lt "$ver" "$(
				IFS=.
				echo "${p[*]:0:${#p[@]}-1}"
			)" || return 1
			;;
		esac
	done
}

function enter_pyenv() {
	print_function_name

	if [ ! -d ".venv" ]; then
		local versions=($(pyenv versions --bare 2>/dev/null | grep '^[0-9]+\.[0-9]+' | sort -V -r))

		if [ ${#versions[@]} -eq 0 ]; then
			echo "No Python versions found in pyenv. Using system Python."
			uv venv
		else
			local pyver_file="" requires_py=""
			[ -f ".python-version" ] && pyver_file=$(head -1 .python-version | tr -d '[:space:]')
			[ -f "pyproject.toml" ] && requires_py=$(grep -oP '(?<=requires-python\s=\s["\x27])[^"\x27]+' pyproject.toml 2>/dev/null | head -1)

			# Show detected constraints
			[ -n "$pyver_file" ] && printf '\033[33mDetected .python-version: %s\033[0m\n' "$pyver_file"
			[ -n "$requires_py" ] && printf '\033[33mDetected requires-python: %s\033[0m\n' "$requires_py"
			[ -n "$pyver_file$requires_py" ] && echo ""

			# Build display labels with compatibility annotations
			local labels=()
			for i in "${!versions[@]}"; do
				local ver="${versions[$i]}" issues=()
				[ -n "$pyver_file" ] && [[ "$ver" != "$pyver_file"* ]] && issues+=(".python-version: $pyver_file")
				[ -n "$requires_py" ] && ! _check_requires_python "$ver" "$requires_py" && issues+=("requires-python: $requires_py")
				if [ ${#issues[@]} -gt 0 ]; then
					local annotation
					annotation=$(
						IFS='; '
						echo "${issues[*]}"
					)
					labels+=("$ver  ($annotation)")
				else
					labels+=("$ver")
				fi
			done

			local selected
			selected=$(printf '%s\n' "${labels[@]}" | gum choose --header "Select Python version for new .venv:")
			selected="${selected%%  (*}"

			local python_bin="$(pyenv prefix "$selected" 2>/dev/null)/bin/python"
			[ ! -x "$python_bin" ] && python_bin="$selected"
			echo "Creating .venv with Python ${selected}..."
			uv venv -p "$python_bin"
		fi
	fi

	source .venv/bin/activate
	echo "Python version: $(python --version 2>&1)"
	pypath
}

function pylint() {
	print_function_name
	# Check if we're in a virtual environment
	if [ -z "${VIRTUAL_ENV}" ]; then
		echo "Not in a virtual environment. Activating..."
		enter_pyenv
	fi
	uv pip install -U black isort ruff

	isort --profile black --skip __init__.py --skip .venv .
	black .
	ruff check --fix .
}

function pipcompiler() {
	print_function_name
	# Check if we're in a virtual environment
	if [ -z "${VIRTUAL_ENV}" ]; then
		echo "Not in a virtual environment. Activating..."
		enter_pyenv
	fi

	# Confirm the activation worked..
	if [ -z "${VIRTUAL_ENV}" ]; then
		echo "Not in a virtual environment. Please activate a virtual environment and try again."
		exit 1
	fi

	echo "Running pip compiler"

	# Check if pyproject.toml exists and has a dependencies section
	if [ -f "pyproject.toml" ] && grep -q '^dependencies\s*=' pyproject.toml; then
		echo "Found pyproject.toml with dependencies, syncing directly..."

		# Sort dependencies alphabetically in pyproject.toml
		echo "Sorting dependencies in pyproject.toml..."
		uv tool run toml-sort --in-place --ignore-case --sort-inline-arrays --no-sort-tables pyproject.toml

		# Build uv sync command with upgrade flag and all extras
		local sync_cmd="uv sync -U --all-extras"

		# Check for dependency-groups (PEP 735 style)
		local dep_groups=$(grep -oP '(?<=^\[dependency-groups\.)[^\]]+' pyproject.toml 2>/dev/null || true)
		for group in ${dep_groups}; do
			echo "Including dependency group: ${group}"
			sync_cmd+=" --group ${group}"
		done

		echo -e "\033[1;33mExecuting: ${sync_cmd}\033[0m"
		eval ${sync_cmd}
		return 0
	else
		# Fall back to requirements/*.in files
		echo "No pyproject.toml found, looking for requirements*.in files..."
		uv pip install -U pip pip-tools

		# Find .in files in the current directory or in requirements/ directory
		if ls requirements*.in &>/dev/null; then
			files=$(ls *.in | grep '^requirements.*in' | sort -V)
		else
			files=$(ls requirements/*.in | grep 'requirements*' | sort -V)
		fi

		echo "Requirements files:"
		echo "${files}"
		# If no files were found, exit
		if [ -z "${files}" ]; then
			echo "No requirements*.in files found."
			return 1
		fi

		# Pip-compile each .in file
		for file in ${files}; do
			echo "Compiling ${file}"
			cat -s ${file} >tmp.txt && mv tmp.txt ${file}
			(
				grep "^-" ${file}
				grep -v "^-" ${file} | sort
			) | sponge ${file}
			rm -f "${file//.in/.txt}"
			uv pip compile "${file}" -U -o ${file//.in/.txt}
		done

		# Find .txt files generated by pip-compile
		txt_files=$(echo "${files}" | sed 's/\.in/.txt/g')
		echo "Generated requirements*.txt files: ${txt_files}"
	fi

	# Build pip install command with each .txt file
	install_command="uv pip sync"
	for txt_file in ${txt_files}; do
		install_command+=" ${txt_file}"
	done

	# Execute the pip install command
	echo -e "\033[1;33mExecuting: ${install_command}\033[0m"
	${install_command}
}

function pyspy_profile() {
	local app_name="$1"
	if [ -z "$app_name" ]; then
		echo "Usage: pyspy_profile <app_name>"
		return 1
	fi

	local pid=$(ps aux | grep "[${app_name:0:1}]${app_name:1}" | awk '{print $2}')
	if [ -z "$pid" ]; then
		echo "No process found matching '$app_name'"
		return 1
	fi

	local output_file="${app_name}_profile.svg"

	echo "Profiling process '$app_name' (PID: $pid)"
	sudo env "PATH=$PATH" py-spy record -o "$output_file" --pid "$pid"

	echo "Profile saved to $output_file"
}

function empty_commit() {
	git commit --allow-empty -m "chore: trigger CI" && git push
}

function merge_main() {
	git pull
	git fetch origin
	git checkout main
	git pull origin main
	git checkout -
	git merge main
}

function new_pr() {
	if [[ $# -eq 0 ]] || [[ $1 =~ [[:space:]] ]]; then
		echo "Error: Argument required with no spaces."
		return 1
	fi

	local branch_name=$1
	if git show-ref --verify --quiet "refs/heads/$branch_name"; then
		echo "Branch '$branch_name' already exists locally."
		git checkout "$branch_name"
	else
		git checkout -b "$branch_name"
	fi
	if [[ -z $(git status --porcelain) ]]; then
		echo "No changes detected. Creating an empty commit if nothing is pushed yet."
		if [[ -z $(git log origin/"$branch_name" 2>/dev/null) ]]; then
			git commit --allow-empty -m "$branch_name"
		fi
	else
		echo "Changes detected. Adding and committing."
		git add .
		git commit -m "$branch_name"
	fi
	git push --set-upstream origin "$branch_name"
	if gh pr view --head "$branch_name" &>/dev/null; then
		echo "Pull request for branch '$branch_name' already exists. Opening it."
		gh pr view --web --head "$branch_name"
	else
		echo "Creating a new pull request for branch '$branch_name'."
		gh pr create --base main --head "$branch_name" --title "$branch_name" --body "$branch_name"
	fi
}

function version_bumper() {
	print_function_name
	gitthefuckout
	pipcompiler
	uuid=$(uuidgen)
	new_pr "bump_reqs_${uuid}"
}

function multi_version_bumper() {
	for dir in "$@"; do
		if [ -d "$dir" ]; then
			echo "Entering directory: $dir"
			cd "$dir"
			enter_pyenv
			version_bumper
			cd ..
			pyenv deactivate
			echo "Exited directory: $dir"
		else
			echo "Directory not found: $dir"
		fi
	done
}

# Sublime Text
alias st=subl

# Pycharm
if [ -f "$HOME/.local/share/JetBrains/Toolbox/scripts/pycharm" ]; then
	alias charm="pycharm . &>/dev/null &"
fi

##
#general
##
alias gohome="cd $CODE_ROOT"

function mkdir_cd() {
	if [ -z "$1" ]; then
		echo "Error: No directory path supplied."
		return 1
	fi

	mkdir -p "$1" && cd "$1"
}

##
#git
##
alias git_compress="git gc --aggressive --prune=now"

# Hard-resets to origin's default branch, discarding local changes on it.
# An optional argument names the branch and skips the lookup.
function gitthefuckout() {
	print_function_name
	local branch="${1:-}"
	if [ -z "$branch" ]; then
		branch=$(git ls-remote --symref origin HEAD | awk '$1 == "ref:" && $3 == "HEAD" { sub("refs/heads/", "", $2); print $2 }')
	fi
	if [ -z "$branch" ]; then
		echo "Cannot resolve the default branch of origin."
		return 1
	fi
	git fetch origin && git checkout -f -B "$branch" "origin/$branch"
}

# Runs in a subshell so the background jobs print no job-control notices.
function attackoftheclones() (
	print_function_name
	local org="${1:-$(basename "$PWD")}"
	local listing name branch index output_dir failed=0 name_width=10
	local names=() actions=() results=()
	listing=$(gh repo list "$org" --limit 1000 --json name,defaultBranchRef --jq '.[] | [.name, (.defaultBranchRef.name // "")] | @tsv') || return 1
	output_dir="$(mktemp -d)" || return 1
	trap 'rm -rf "$output_dir"' EXIT

	while IFS=$'\t' read -r name branch; do
		[ -n "$name" ] || continue
		index=${#names[@]}
		names[index]="$name"
		_throttle_jobs
		if [ -d "$name" ]; then
			actions[index]="reset"
			(
				cd "$name" && gitthefuckout "$branch" >"$output_dir/$index.log" 2>&1
				echo "$?" >"$output_dir/$index.status"
			) &
		else
			actions[index]="clone"
			(
				gh repo clone "$org/$name" >"$output_dir/$index.log" 2>&1
				echo "$?" >"$output_dir/$index.status"
			) &
		fi
	done <<<"$listing"
	wait

	for index in "${!names[@]}"; do
		results[index]="OK"
		if [ "$(<"$output_dir/$index.status")" != 0 ]; then
			results[index]="FAILED"
			failed=1
		fi
		((${#names[index]} > name_width)) && name_width=${#names[index]}
	done

	printf '| %-*s | %-6s | %-6s |\n' "$name_width" "Repository" "Action" "Result"
	printf '|-%s-|--------|--------|\n' "$(printf '%*s' "$name_width" '' | tr ' ' '-')"
	for index in "${!names[@]}"; do
		printf '| %-*s | %-6s | %-6s |\n' "$name_width" "${names[index]}" "${actions[index]}" "${results[index]}"
	done

	for index in "${!names[@]}"; do
		[ "${results[index]}" = "FAILED" ] || continue
		printf '\n%s:\n' "${names[index]}"
		cat "$output_dir/$index.log"
	done

	return "$failed"
)

alias multipull="find . -mindepth 1 -maxdepth 1 -type d -print -exec git -C {} pull \;"

function git_https_to_ssh() {
	# Get the fetch URL
	url=$(git remote -v | grep fetch | awk '{print $2}')

	# Check if it's an HTTPS URL
	if [[ $url != https://* ]]; then
		echo "Remote origin is not an HTTPS URL. No change made."
		return 1
	fi

	# Convert the HTTPS URL to SSH format
	ssh_url="git@${url#https://}"
	ssh_url="${ssh_url/\//:}"
	ssh_url="${ssh_url/\/.git/.git}"

	# Set the new URL
	git remote set-url origin $ssh_url

	echo "Origin URL successfully changed to SSH format:"
	git remote -v
}

function remove_offline_runners() {
	local ORG_NAME=$1
	local SLEEP_TIME=${2:-0.5} # Optional: second argument for sleep time, default is 0.5 seconds

	while true; do
		# Fetch all runners, handle pagination
		runners=$(gh api -X GET /orgs/$ORG_NAME/actions/runners --paginate)

		# Parse and filter offline runners
		offline_runners=$(echo "$runners" | jq -r '.runners[] | select(.status == "offline") | .id')

		# Check if there are no more offline runners
		if [ -z "$offline_runners" ]; then
			log "No more offline runners to remove."
			break
		fi

		# Loop through and remove each offline runner
		for runner_id in $offline_runners; do
			log "Removing offline runner with ID: $runner_id"
			gh api -X DELETE /orgs/$ORG_NAME/actions/runners/$runner_id
			sleep $SLEEP_TIME
		done

		log "Cycle complete, checking for more offline runners..."
	done

	log "All offline runners removed."
}

##
#K8s
##
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
function kube_ghcr_secret() {
	if [ "$#" -ne 1 ]; then
		echo "Usage: kube_secret <namespace>"
		return 1
	fi
	local namespace="$1"
	if ! kubectl get namespace "$namespace" >/dev/null 2>&1; then
		echo "Namespace '$namespace' does not exist. Creating it..."
		kubectl create namespace "$namespace"
	fi
	kubectl create secret docker-registry ghcr-credentials \
		--docker-server=https://ghcr.io \
		--docker-username="$(git config --global user.name)" \
		--docker-password="$(gh auth token)" \
		-n "$namespace"
}
alias helm_launch='helm template helm/ | kubectl apply -f -'
alias helm_kill='helm template helm/ | kubectl delete -f -'
##
#Docker
##

function postgres_docker_reset() {
	sudo apt-get install bridge-utils
	sudo pkill docker
	sudo iptables -t nat -F
	sudo ifconfig docker0 down
	sudo brctl delbr docker0
	sudo service docker restart
}

function ghcr_docker_login() {
	print_function_name
	if [ -z "$1" ]; then
		echo "No username supplied!"
		return 1
	fi

	local USERNAME=$1
	local GH_TOKEN=$(gh auth token)
	if [ -z "$GH_TOKEN" ]; then
		echo "No token available from 'gh auth token'!"
		return 1
	fi
	echo $GH_TOKEN | docker login ghcr.io -u $USERNAME --password-stdin
}
function dockeredo() {
	print_function_name
	local NETWORK_NAME="main"
	docker compose down -v

	if ! docker network ls | grep -q " $NETWORK_NAME "; then
		docker network create $NETWORK_NAME
	fi
	docker compose up -d --remove-orphans
}
alias dockill='docker rm -vf $(docker ps -aq)'
alias dockoff='dockill; docker rmi -f $(docker images -aq); docker system prune -f; docker network create main'
alias dockercontainers='docker ps --format="table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}" | (read -r; printf "%s\n" "$REPLY"; sort -k 2,2 -k 1,1 )'

dockerperv() {
	print_function_name
	sleep_time_secs=2
	sort_option="-k 2,2 -k 1,1"
	if [ "$1" ]; then
		case "$(echo "$1" | tr '[:upper:]' '[:lower:]')" in
		name)
			sort_option="-k 1,1 -k 2,2"
			;;
		image)
			sort_option="-k 2,2 -k 1,1"
			;;
		*)
			echo "Invalid argument. Sorting by default (image)."
			;;
		esac
	fi
	while true; do
		clear
		echo "Every $sleep_time_secs s: dockercontainers: $(date)"
		docker ps --format="table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}" | (
			read -r
			printf "%s\n" "$REPLY"
			sort $sort_option
		)
		sleep $sleep_time_secs
	done
}

function dockerbuild() {
	print_function_name
	sleep_time_secs=2
	print_function_name
	if [ -z "$1" ]; then
		echo "No tag supplied!"
		return 1
	fi
	local NEW_TAG=$1
	if [[ ! -f ~/.packagr_details ]]; then
		echo "Error: File ~/.packagr_details does not exist!"
		return 1
	fi
	docker build -t $NEW_TAG --target runtime --secret id=env,src=~/.packagr_details .
	docker image push $NEW_TAG
}

docker_build_with_creds() {
	print_function_name
	local image_name="$(basename "$PWD" | tr '-' '_')"
	local target="runtime"
	local dockerfile="Dockerfile"
	local netrc_file="$HOME/.netrc"
	local cargo_credentials_file="$HOME/.cargo/credentials.toml"
	local temp_secrets_file=$(mktemp)

	# Parse named arguments
	while [[ $# -gt 0 ]]; do
		case "$1" in
		--image-name)
			image_name="$2"
			shift 2
			;;
		--target)
			target="$2"
			shift 2
			;;
		--dockerfile)
			dockerfile="$2"
			shift 2
			;;
		--netrc)
			netrc_file="$2"
			shift 2
			;;
		--cargo_credentials)
			cargo_credentials_file="$2"
			shift 2
			;;
		*)
			echo "Unknown option: $1"
			return 1
			;;
		esac
	done

	# Extract username and password from .netrc
	local username=$(awk '/machine api.packagr.app/ {print $4}' "$netrc_file")
	local password=$(awk '/machine api.packagr.app/ {print $6}' "$netrc_file")

	# Extract the SHIPYARD_TOKEN from credentials.toml
	local shipyard_token=$(grep -A1 '^\[registries\.' "$cargo_credentials_file" | grep 'token' | sed -E 's/token = "(.*)"/\1/')

	# Create temporary secrets file
	echo "PACKAGR_USERNAME=$username" >"$temp_secrets_file"
	echo "PACKAGR_PASSWORD=$password" >>"$temp_secrets_file"
	echo "SHIPYARD_TOKEN=$shipyard_token" >>"$temp_secrets_file"
	echo "SSH_PRIVATE_KEY=$(cat ~/.ssh/id_ed25519 | base64 | tr -d '\n')" >>"$temp_secrets_file"

	# Build Docker image
	local build_command="DOCKER_BUILDKIT=1 docker build \
        --secret id=env,src=\"$temp_secrets_file\" \
        -t \"$image_name\" \
        -f \"$dockerfile\""

	# Add target if specified
	if [[ -n "$target" ]]; then
		build_command+=" --target \"$target\""
	fi

	build_command+=" ."

	eval $build_command

	# Remove temporary secrets file
	rm "$temp_secrets_file"

	echo "Docker image $image_name built successfully."
}

function shipyard_delete_old_versions() {
	# Hard-deletes all but the N newest versions of a crate from shipyard.rs.
	# Cookie + csrf come from a logged-in browser session.
	# Optional env:
	#   SHIPYARD_ORG          default: low-observable-technology
	#   SHIPYARD_INDEX_URL    default: ssh://git@ssh.shipyard.rs/<org>/crate-index.git
	print_function_name
	local crate="$1"
	local keep="$2"
	local cookie="$3"
	local csrf="$4"
	local org="${SHIPYARD_ORG:-low-observable-technology}"
	local index_url="${SHIPYARD_INDEX_URL:-ssh://git@ssh.shipyard.rs/$org/crate-index.git}"

	if [[ -z "$crate" || -z "$keep" || -z "$cookie" || -z "$csrf" ]]; then
		echo "Usage: shipyard_delete_old_versions <crate-name> <num-versions-to-keep> <cookie-header> <csrf-token>"
		echo "  <cookie-header>  full Cookie value from a logged-in browser session (shipyard_cid + shipyard_auth + shipyard_csrf)"
		echo "  <csrf-token>     value of the shipyard_csrf cookie"
		echo "Tip: prefix the command with a space if HISTCONTROL=ignorespace to keep secrets out of history."
		return 1
	fi
	if ! [[ "$keep" =~ ^[0-9]+$ ]]; then
		echo "Error: <num-versions-to-keep> must be a non-negative integer"
		return 1
	fi
	for cmd in curl jq git; do
		if ! command -v "$cmd" >/dev/null 2>&1; then
			echo "Error: required command '$cmd' not found"
			return 1
		fi
	done

	# Cargo's sparse-index sharding scheme.
	local lc=$(echo "$crate" | tr '[:upper:]' '[:lower:]')
	local len=${#lc}
	local index_path
	case "$len" in
	1) index_path="1/$lc" ;;
	2) index_path="2/$lc" ;;
	3) index_path="3/${lc:0:1}/$lc" ;;
	*) index_path="${lc:0:2}/${lc:2:2}/$lc" ;;
	esac

	local index_dir=$(mktemp -d -t shipyard-index.XXXXXX)
	echo "Cloning index from $index_url..."
	if ! git clone -q --depth 1 "$index_url" "$index_dir" 2>&1; then
		echo "Error: failed to clone index"
		rm -rf "$index_dir"
		return 1
	fi

	local index_file="$index_dir/$index_path"
	if [[ ! -f "$index_file" ]]; then
		echo "Error: crate '$crate' not found in index at $index_path"
		rm -rf "$index_dir"
		return 1
	fi

	local versions_sorted=$(jq -r '.vers' "$index_file" | sort -V -r)
	rm -rf "$index_dir"

	if [[ -z "$versions_sorted" ]]; then
		echo "No versions of '$crate' found in index."
		return 0
	fi

	local total=$(echo "$versions_sorted" | wc -l)
	echo "Found $total version(s) of '$crate'."
	if [[ "$total" -le "$keep" ]]; then
		echo "Keeping $keep — nothing to delete."
		return 0
	fi

	local to_delete=$(echo "$versions_sorted" | tail -n +$((keep + 1)))
	local to_keep=$(echo "$versions_sorted" | head -n "$keep")

	echo
	echo "Will KEEP ($keep newest):"
	echo "$to_keep" | sed 's/^/  + /'
	echo
	echo "Will DELETE ($(echo "$to_delete" | wc -l) version(s)) — THIS IS PERMANENT:"
	echo "$to_delete" | sed 's/^/  - /'
	echo

	read -r -p "Proceed with hard deletion? [y/N] " confirm
	if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
		echo "Aborted."
		return 0
	fi

	local ua='Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/147.0.0.0 Safari/537.36'
	local tmpout=$(mktemp)
	local failures=0
	while IFS= read -r version; do
		[[ -z "$version" ]] && continue
		local url="https://shipyard.rs/$org/crates/$crate/$version/delete"
		echo -n "Deleting $crate@$version... "
		local code=$(curl -sS -o "$tmpout" -w '%{http_code}' -X DELETE "$url" \
			-H 'accept: application/json' \
			-H 'content-type: application/json' \
			-H 'origin: https://shipyard.rs' \
			-H "referer: $url" \
			-H "user-agent: $ua" \
			-H "cookie: $cookie" \
			--data "{\"krate_name\":\"$crate\",\"krate_version\":\"$version\",\"csrf_token\":\"$csrf\"}")
		if [[ "$code" =~ ^2 ]]; then
			echo "OK ($code)"
		else
			echo "FAILED ($code): $(cat "$tmpout")"
			failures=$((failures + 1))
		fi
		sleep 0.3
	done <<<"$to_delete"
	rm -f "$tmpout"

	if [[ "$failures" -gt 0 ]]; then
		echo "Done with $failures failure(s)."
		return 1
	fi
	echo "Done."
}

function copy_to_k3s() {
	local image_name=$1

	if [ -z "$image_name" ]; then
		echo "Usage: import_image_to_k3s <image_name:tag>"
		return 1
	fi

	echo "Saving Docker image $image_name..."
	docker save "$image_name" | sudo k3s ctr images import -

	if [ $? -ne 0 ]; then
		echo "Failed to import the image into k3s."
		return 1
	fi

	echo "Image $image_name successfully imported into k3s."
	echo "Listing the imported image in k3s..."
	sudo k3s ctr images ls | grep "$image_name"
}

##
# AWS
##
function ecsclusters() {
	clusters=$(aws ecs list-clusters --output json | jq -r '.clusterArns[]')
	declare -a cluster_info

	for cluster in $clusters; do
		cluster_name=$(echo $cluster | rev | cut -d'/' -f1 | rev)
		if [[ -z "$1" ]] || [[ $cluster_name == *$1* ]]; then
			task_counts=$(aws ecs describe-clusters --clusters $cluster --output json --query 'clusters[0].{runningTasksCount:runningTasksCount, pendingTasksCount:pendingTasksCount}')
			running_tasks=$(echo $task_counts | jq -r '.runningTasksCount')
			pending_tasks=$(echo $task_counts | jq -r '.pendingTasksCount')
			cluster_info+=("$cluster_name $running_tasks $pending_tasks")
		fi
	done

	# Print the table header with borders
	printf "+--------------------------------------------------+---------------+---------------+\n"
	printf "| %-48s | %-13s | %-13s |\n" "ClusterName" "RunningTasks" "PendingTasks"
	printf "+--------------------------------------------------+---------------+---------------+\n"

	# Print each row of the table
	for info in "${cluster_info[@]}"; do
		printf "| %-48s | %-13s | %-13s |\n" $info
	done | sort

	# Bottom border of the table
	printf "+--------------------------------------------------+---------------+---------------+\n"
}

function awsperv() {
	viddy -n 10 -x bash -ic "ecsclusters $1"
}

function ssh_aws() {
	if [ -z "$1" ] || [ -z "$2" ]; then
		echo "Usage: ssh_aws <region> <host>"
		return 1
	fi

	region="$1"
	host="$2"
	pem_file="~/.ssh/aws_key_${region}.pem"

	if [ ! -f "${pem_file/#\~/$HOME}" ]; then
		echo "PEM file for region $region does not exist: $pem_file"
		return 1
	fi

	ssh -i "${pem_file}" ec2-user@"$host"
}

##
#vpn
##
function start_vpn {
	print_function_name
	pushd ~/vpn >/dev/null
	source ./start_vpn.sh
	popd >/dev/null
}

export JSON_LINE_WIDTH=180

# Formatters
_fmt_files() {
	if git rev-parse --is-inside-work-tree &>/dev/null; then
		git ls-files --cached --others --exclude-standard -- "$@" |
			\grep -Ev '^(\.venv/|target/)'
	else
		local find_args=()
		for pat in "$@"; do
			[[ ${#find_args[@]} -gt 0 ]] && find_args+=(-o)
			find_args+=(-iname "$pat")
		done
		find . -type f \( "${find_args[@]}" \) \
			-not -path "./.venv/*" -not -path "./target/*"
	fi
}

_formatter_run_quiet() {
	local output
	local status

	output="$("$@" 2>&1)"
	status=$?
	if [ "$status" -ne 0 ] && [ -n "$output" ]; then
		printf '%s\n' "$output" >&2
	fi
	return "$status"
}

# Prints "<checksum> <size> <path>" per existing file, in one process.
_formatter_signatures() {
	[ $# -gt 0 ] || return 0
	cksum -- "$@" 2>/dev/null
}

# Callers declare _formatter_snapshot_paths and the associative array
# _formatter_snapshot_signatures as locals.
_formatter_snapshot_files() {
	local sum size file
	mapfile -t _formatter_snapshot_paths < <(_fmt_files "$@")
	_formatter_snapshot_signatures=()
	while read -r sum size file; do
		_formatter_snapshot_signatures[$file]="$sum $size"
	done < <(_formatter_signatures "${_formatter_snapshot_paths[@]}")
}

_formatter_log_snapshot_changes() {
	local sum size file
	local -A after=()
	while read -r sum size file; do
		after[$file]="$sum $size"
	done < <(_formatter_signatures "${_formatter_snapshot_paths[@]}")
	for file in "${_formatter_snapshot_paths[@]}"; do
		if [ "${_formatter_snapshot_signatures[$file]:-}" != "${after[$file]:-}" ]; then
			log "$file"
		fi
	done
}

# Set JSON_LINE_WIDTH to control max line width for simple arrays (default: 80)
formatter_json() {
	local files=() file
	mapfile -t files < <(_fmt_files '*.json' '*.json5')
	[ ${#files[@]} -gt 0 ] || return 0

	# Reformat in place: sort keys, align colons, pack scalar arrays
	# wide, and PRESERVE comments. Parses json and json5 natively (no
	# json5->json pre-pass), so // and /* */ comments survive on both.
	# Heavy lifting lives in ~/.local/bin/json_formatter.py (copied by setup).
	# One run for every file: each python3 start costs ~0.25 s in pyenv's shim.
	if command -v python3 &>/dev/null; then
		command python3 "$HOME/.local/bin/json_formatter.py" --width "${JSON_LINE_WIDTH:-80}" "${files[@]}" |
			while IFS= read -r file; do
				log "$file"
			done
		return "${PIPESTATUS[0]}"
	fi
	command -v jq &>/dev/null || return 1
	for file in "${files[@]}"; do
		jq -S '.' "$file" >"$file.tmp" && mv "$file.tmp" "$file"
	done
}

formatter_sql() {
	local _formatter_snapshot_paths=()
	local -A _formatter_snapshot_signatures=()
	_formatter_snapshot_files '*.sql'
	[ ${#_formatter_snapshot_paths[@]} -gt 0 ] || return 0
	_formatter_run_quiet pg_format --keyword-case=2 --type-case=2 --comma-break --no-extra-line --inplace "${_formatter_snapshot_paths[@]}"
	_formatter_log_snapshot_changes
}

formatter_shell() {
	local files=() file
	mapfile -t files < <(_fmt_files '*.sh' '.bashrc' '.bash_aliases')
	[ ${#files[@]} -gt 0 ] || return 0
	shfmt -l -w "${files[@]}" | while IFS= read -r file; do
		log "$file"
	done
	return "${PIPESTATUS[0]}"
}

alias ti='terraform init'
alias tp='terraform plan'
alias tf='terraform fmt --recursive'
alias ta='terraform apply'
alias taaa='terraform apply --auto-approve'

formatter() {
	local _formatter_snapshot_paths=()
	local -A _formatter_snapshot_signatures=()

	# Keep these in the foreground so interactive shells do not print job IDs
	# and completion notices around the formatter's own timestamped output.
	formatter_json
	formatter_sql
	formatter_shell
	# Check for Python project
	if [ -f pyproject.toml ] || ls *.py &>/dev/null || [ -d .venv/ ]; then
		if [ -n "$VIRTUAL_ENV" ]; then
			if command -v ruff &>/dev/null; then
				_formatter_snapshot_files '*.py' '*.pyi' '*.ipynb'
				_formatter_run_quiet ruff check --fix --quiet .
				_formatter_run_quiet ruff format --quiet .
				_formatter_log_snapshot_changes
			fi
		fi
	fi

	# Check for Rust project
	if [ -f Cargo.toml ]; then
		if command -v cargo &>/dev/null; then
			_formatter_snapshot_files '*.rs'
			_formatter_run_quiet cargo +nightly fmt
			_formatter_log_snapshot_changes
		fi
	fi

	# Terraform (terraform fmt)
	if command -v terraform &>/dev/null; then
		_formatter_snapshot_files '*.tf'
		if [ ${#_formatter_snapshot_paths[@]} -gt 0 ]; then
			_formatter_run_quiet terraform fmt --recursive
			_formatter_log_snapshot_changes
		fi
	fi
}

# iTerm2 — apply custom global key bindings (run from Terminal.app with iTerm2 closed)
function iterm2_fix_keys() {
	if pgrep -q iTerm2; then
		echo "Quit iTerm2 first, then re-run this from Terminal.app"
		return 1
	fi
	local plist="$HOME/Library/Preferences/com.googlecode.iterm2.plist"
	/usr/libexec/PlistBuddy -c "Delete :GlobalKeyMap" "$plist" 2>/dev/null || true
	/usr/libexec/PlistBuddy -c "Add :GlobalKeyMap dict" "$plist"
	/usr/libexec/PlistBuddy -c "Add :GlobalKeyMap:0x6f-0x100000 dict" "$plist"
	/usr/libexec/PlistBuddy -c "Add :GlobalKeyMap:0x6f-0x100000:Action integer 25" "$plist"
	/usr/libexec/PlistBuddy -c "Add :GlobalKeyMap:0x6f-0x100000:Text string ''" "$plist"
	/usr/libexec/PlistBuddy -c "Add :GlobalKeyMap:0x65-0x100000 dict" "$plist"
	/usr/libexec/PlistBuddy -c "Add :GlobalKeyMap:0x65-0x100000:Action integer 26" "$plist"
	/usr/libexec/PlistBuddy -c "Add :GlobalKeyMap:0x65-0x100000:Text string ''" "$plist"
	echo "GlobalKeyMap updated — open iTerm2 now"
}

# magpie_mirror — pull a curated set of credential / config files from another
# machine (typically over Tailscale). Magpies are notorious for collecting
# shiny things, which is exactly what credentials are.
# Directories are passed with trailing slashes so scp_mirror mirrors contents
# (no ~/vpn/vpn/vpn/… nesting on repeat runs).
magpie_mirror() {
	if [ $# -ne 1 ]; then
		echo "Usage: magpie_mirror <host>"
		echo "  Mirrors personal config/credentials from <host> onto this machine."
		return 1
	fi
	scp_mirror "$1" \
		~/.personal \
		~/.netrc \
		~/vpn/ \
		~/.aws/ \
		~/.cargo/credentials.toml \
		~/.claude/CLAUDE.md \
		~/.ssh/aws_key_dublin.pem
}

# Prefix Claude/Codex tab titles with the launch directory.
# Falls back to the plain command without a terminal or the wrapper.
_title_prefixed() {
	if [ -t 0 ] && [ -t 1 ] && [ -t 2 ] && type -P "$1" >/dev/null && type -P title-prefix >/dev/null; then
		title-prefix "$@"
		return
	fi
	command "$@"
}
claude() { _title_prefixed claude "$@"; }
codex() { _title_prefixed codex "$@"; }

# Fun
alias yolo='claude --dangerously-skip-permissions'
alias yodex='codex --dangerously-bypass-approvals-and-sandbox'

# tmux_yolo/tmux_yodex <project> — attach to a persistent AI tmux session on the
# project's machine, creating it (and resuming a conversation) when absent.
# Projects and hosts live in Syncthing's dotfiles folder so all machines agree.
# --projects lists the mapped projects.
TMUX_AI_CONFIG="$HOME/dotfiles/tmux_ai"

_tmux_ai_names() {
	awk '!/^[[:space:]]*(#|$)/ { print $1 }' "$TMUX_AI_CONFIG/$1" 2>/dev/null
}

_tmux_ai_lookup() {
	awk -v n="$1" '$1 == n { print $2, $3; exit }' "$TMUX_AI_CONFIG/projects" 2>/dev/null
}

# Tailscale names match the SSH targets; macOS `hostname -s` does not.
# The name is cached per shell because `tailscale status` takes ~0.25 s.
_tmux_ai_is_self() {
	[ -n "${_TMUX_AI_SELF:-}" ] ||
		_TMUX_AI_SELF=$(tailscale status --peers=false 2>/dev/null | awk 'NR == 1 { print $2 }')
	[ "$1" = "${_TMUX_AI_SELF:-$(hostname -s)}" ]
}

# Prints a shell script that fails unless the mapped path exists where it runs.
# Paths are validated on entry, so double quotes suffice; ~ expands on the target.
_tmux_ai_cd_check() {
	local dir="\"$1\""
	[[ $1 == \~/* ]] && dir="\"\$HOME/${1#\~/}\""
	echo "dir=$dir; [ -d \"\$dir\" ] || { echo \"$1 does not exist on \$(hostname -s)\" >&2; exit 1; }"
}

_tmux_ai_run() {
	if _tmux_ai_is_self "$1"; then
		bash -c "$2"
		return
	fi
	# shellcheck disable=SC2029 # The script is built to run remotely.
	ssh "$1" "$2"
}

_tmux_ai_add() {
	local name=$1 hosts host path
	mapfile -t hosts < <(_tmux_ai_names hosts)
	if [ ${#hosts[@]} -eq 0 ]; then
		echo "No hosts listed in $TMUX_AI_CONFIG/hosts" >&2
		return 1
	fi
	host=$(gum choose --header "'$name' is not mapped yet. Choose its host:" "${hosts[@]}") || return 1
	# shellcheck disable=SC2088 # The tilde is expanded on the target host.
	read -e -r -p "Path on $host: " -i "~/CODE/git/" path || return 1
	if [[ ! $path =~ ^(~/|/)[A-Za-z0-9_./-]+$ ]]; then
		echo "Path must start with ~/ or / and contain no spaces or shell characters" >&2
		return 1
	fi
	_tmux_ai_run "$host" "$(_tmux_ai_cd_check "$path")" || return
	mkdir -p "$TMUX_AI_CONFIG"
	printf '%-16s %-20s %s\n' "$name" "$host" "$path" >>"$TMUX_AI_CONFIG/projects"
}

_tmux_ai() {
	local tool=$1 name=$2 host path
	if [ "$name" = --projects ]; then
		if [ ! -f "$TMUX_AI_CONFIG/projects" ]; then
			echo "No projects mapped yet; $TMUX_AI_CONFIG/projects is missing (has Syncthing synced?)" >&2
			return 1
		fi
		awk '!/^[[:space:]]*(#|$)/ { printf "%-16s %-20s %s\n", $1, $2, $3 }' "$TMUX_AI_CONFIG/projects"
		return
	fi
	if [[ ! $name =~ ^[A-Za-z0-9_-]+$ ]]; then
		echo "Usage: tmux_$tool <project>|--projects  (letters, digits, _ and - only)" >&2
		return 1
	fi
	read -r host path < <(_tmux_ai_lookup "$name")
	if [ -z "$host" ]; then
		_tmux_ai_add "$name" || return
		read -r host path < <(_tmux_ai_lookup "$name")
	fi
	local session="$tool-$name" start
	# Resume pickers stall when the directory has no conversations.
	# shellcheck disable=SC2016 # Expanded on the target host.
	start='cmd=yolo; ls "$HOME/.claude/projects/$(printf %s "$dir" | tr -c A-Za-z0-9 -)"/*.jsonl >/dev/null 2>&1 && cmd="yolo --resume"'
	# Codex records each session's directory on the first line of its log.
	# shellcheck disable=SC2016 # Expanded on the target host.
	[ "$tool" = yodex ] && start='cmd=yodex; find "${CODEX_HOME:-$HOME/.codex}/sessions" -name "*.jsonl" -exec head -qn1 {} + 2>/dev/null | grep -qF "\"cwd\":\"$dir\"" && cmd="yodex resume"'
	# The alias runs inside the session's interactive shell, which outlives it.
	local script
	script="tmux has-session -t '=$session' 2>/dev/null || { $(_tmux_ai_cd_check "$path")
$start
tmux new-session -d -s '$session' -c \"\$dir\" && tmux send-keys -t '=$session:' \"\$cmd\" Enter; } || exit"
	if ! _tmux_ai_is_self "$host"; then
		ssh -t "$host" "$script
exec tmux attach -t '=$session'"
		return
	fi
	bash -c "$script" || return
	if [ -n "$TMUX" ]; then
		tmux switch-client -t "=$session"
		return
	fi
	tmux attach -t "=$session"
}
tmux_yolo() { _tmux_ai yolo "$@"; }
tmux_yodex() { _tmux_ai yodex "$@"; }

_tmux_ai_complete() {
	mapfile -t COMPREPLY < <(compgen -W "--projects $(_tmux_ai_names projects)" -- "${COMP_WORDS[COMP_CWORD]}")
}
complete -F _tmux_ai_complete tmux_yolo tmux_yodex

function laughing_at_idiots() {
	# sudo apt-get install -y fswebcam imagemagick
	(
		insults=(
			"MASSIVE FUCKING MORON"
			"YOU FOOL"
			"HAHA HACKED YA"
		)
		random_index=$((RANDOM % ${#insults[@]}))
		random_insult="${insults[$random_index]}"

		filepath="/tmp/mug.jpeg"
		fswebcam -r 1080x1920 --skip 100 "$filepath" >/dev/null 2>&1
		convert "$filepath" -gravity North -pointsize 72 -fill red -annotate 0 "$random_insult" "$filepath" >/dev/null 2>&1
		eog -f "$filepath" >/dev/null 2>&1
	) >/dev/null 2>&1 &
	disown
}
