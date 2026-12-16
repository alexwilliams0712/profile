#!/bin/bash

SETUP_PROGRESS_ENABLED=0
SETUP_PROGRESS_PINNED=0
SETUP_PROGRESS_REFRESH_PID=""
SETUP_PROGRESS_ROWS=0
SETUP_PROGRESS_COLUMNS=0
SETUP_PROGRESS_FOOTER_ROWS=2

setup_progress_label() {
	local name=$1 label

	case "$name" in
	install_command_line_tools) label="Install Xcode command line tools" ;;
	install_protonvpn) label="Install Proton VPN" ;;
	install_t3_code) label="Install T3 Code" ;;
	btop_install) label="Install btop" ;;
	webinstalls | install_webtools) label="Install web tools" ;;
	ssh_stuff) label="Configure SSH" ;;
	apt_upgrader) label="Upgrade Ubuntu packages" ;;
	set_git_config) label="Configure Git" ;;
	install_*) label="Install ${name#install_}" ;;
	configure_*) label="Configure ${name#configure_}" ;;
	setup_*) label="Set up ${name#setup_}" ;;
	copy_*) label="Copy ${name#copy_}" ;;
	*) label=$name ;;
	esac
	printf '%s' "${label//_/ }"
}

setup_progress_start() {
	local step
	SETUP_PROGRESS_LABELS=()
	for step in "$@"; do
		SETUP_PROGRESS_LABELS+=("$(setup_progress_label "$step")")
	done
	SETUP_PROGRESS_STATES=()
	SETUP_PROGRESS_CURRENT=0
	SETUP_PROGRESS_TOTAL=$#
	SETUP_PROGRESS_FAILED=0
	SETUP_PROGRESS_STARTED=$SECONDS
	if [ "$#" -eq 0 ] || [ "${TERM:-dumb}" = dumb ] ||
		! { : </dev/tty >/dev/tty; } 2>/dev/null; then
		return 0
	fi

	SETUP_PROGRESS_ENABLED=1
	SETUP_PROGRESS_BLUE=""
	SETUP_PROGRESS_GREEN=""
	SETUP_PROGRESS_RED=""
	SETUP_PROGRESS_MUTED=""
	SETUP_PROGRESS_BOLD=""
	SETUP_PROGRESS_RESET=""
	if [ -z "${NO_COLOR:-}" ]; then
		SETUP_PROGRESS_BLUE=$'\033[38;2;108;142;168m'
		SETUP_PROGRESS_GREEN=$'\033[38;2;155;179;150m'
		SETUP_PROGRESS_RED=$'\033[38;2;237;158;152m'
		SETUP_PROGRESS_MUTED=$'\033[38;2;106;102;94m'
		SETUP_PROGRESS_BOLD=$'\033[1m'
		SETUP_PROGRESS_RESET=$'\033[0m'
	fi
}

setup_progress_write() {
	printf '%b' "$@" 2>/dev/null >/dev/tty || true
}

setup_progress_restore() {
	local first_row=$((SETUP_PROGRESS_ROWS - SETUP_PROGRESS_FOOTER_ROWS + 1))

	if [ "$SETUP_PROGRESS_PINNED" -eq 1 ]; then
		setup_progress_write "\033[r\033[${first_row};1H\033[J"
		SETUP_PROGRESS_PINNED=0
	fi
}

setup_progress_layout() {
	local size rows columns grid_columns plan_rows
	local old_rows=$SETUP_PROGRESS_ROWS old_columns=$SETUP_PROGRESS_COLUMNS
	local repin=${1:-0} output_row

	SETUP_PROGRESS_LAYOUT_CHANGED=0
	size=$(stty size 2>/dev/null </dev/tty) || return 1
	rows=${size%% *}
	columns=${size##* }
	case "$rows:$columns" in
	*[!0-9:]* | :* | *:) return 1 ;;
	esac
	if [ "$rows" -lt 6 ] || [ "$columns" -lt 36 ]; then
		setup_progress_restore
		return 1
	fi
	if [ "$SETUP_PROGRESS_PINNED" -eq 1 ] &&
		[ "$old_rows" -eq "$rows" ] && [ "$old_columns" -eq "$columns" ]; then
		if [ "$repin" -eq 1 ]; then
			output_row=$((rows - SETUP_PROGRESS_FOOTER_ROWS))
			setup_progress_write "\033[1;${output_row}r\033[${output_row};1H"
		fi
		return 0
	fi

	setup_progress_restore
	SETUP_PROGRESS_ROWS=$rows
	SETUP_PROGRESS_COLUMNS=$columns
	SETUP_PROGRESS_GRID_COLUMNS=0
	SETUP_PROGRESS_FOOTER_ROWS=2
	grid_columns=$((columns / 28))
	plan_rows=$(((SETUP_PROGRESS_TOTAL + grid_columns - 1) / grid_columns))
	if [ "$plan_rows" -le $((rows / 2)) ] && [ "$((rows - plan_rows))" -ge 8 ]; then
		SETUP_PROGRESS_GRID_COLUMNS=$grid_columns
		SETUP_PROGRESS_FOOTER_ROWS=$((plan_rows + 2))
	fi

	output_row=$((rows - SETUP_PROGRESS_FOOTER_ROWS))
	SETUP_PROGRESS_PINNED=1
	SETUP_PROGRESS_LAYOUT_CHANGED=1
	setup_progress_write "\033[$((output_row + 1));1H\033[J\033[1;${output_row}r\033[${output_row};1H"
}

setup_progress_marker() {
	case "$1" in
	running) SETUP_PROGRESS_MARKER="${SETUP_PROGRESS_BLUE}●" ;;
	done) SETUP_PROGRESS_MARKER="${SETUP_PROGRESS_GREEN}✓" ;;
	failed) SETUP_PROGRESS_MARKER="${SETUP_PROGRESS_RED}×" ;;
	*) SETUP_PROGRESS_MARKER="${SETUP_PROGRESS_MUTED}·" ;;
	esac
}

setup_progress_summary() {
	local elapsed=$((SECONDS - SETUP_PROGRESS_STARTED))
	local percent=$((SETUP_PROGRESS_CURRENT * 100 / SETUP_PROGRESS_TOTAL))
	local details track_width filled empty

	printf -v details '%d/%d steps  %d%%' "$SETUP_PROGRESS_CURRENT" "$SETUP_PROGRESS_TOTAL" "$percent"
	if [ "$SETUP_PROGRESS_FAILED" -gt 0 ]; then
		details+="  ${SETUP_PROGRESS_FAILED} failed"
	fi
	printf -v details '%s  %d:%02d' "$details" "$((elapsed / 60))" "$((elapsed % 60))"
	track_width=$((SETUP_PROGRESS_COLUMNS - ${#details} - 12))
	if [ "$track_width" -gt 20 ]; then
		track_width=20
	fi
	printf -v SETUP_PROGRESS_SUMMARY '  %sSetup%s  %.*s' \
		"$SETUP_PROGRESS_BOLD" "$SETUP_PROGRESS_RESET" "$((SETUP_PROGRESS_COLUMNS - 10))" "$details"
	if [ "$track_width" -ge 6 ]; then
		printf -v filled '%*s' "$((track_width * percent / 100))" ''
		printf -v empty '%*s' "$((track_width - ${#filled}))" ''
		SETUP_PROGRESS_SUMMARY+="  ${SETUP_PROGRESS_BLUE}${filled// /━}${SETUP_PROGRESS_MUTED}${empty// /─}${SETUP_PROGRESS_RESET}"
	fi
}

setup_progress_render() {
	local draw_grid=$1 output=$'\0337'
	local columns=$SETUP_PROGRESS_GRID_COLUMNS
	local active_row=$((SETUP_PROGRESS_ROWS - 1))
	local first_row=$((SETUP_PROGRESS_ROWS - SETUP_PROGRESS_FOOTER_ROWS + 1))
	local ix row column cell_width line elapsed

	if [ "$draw_grid" -eq 1 ] && [ "$columns" -gt 0 ]; then
		cell_width=$((SETUP_PROGRESS_COLUMNS / columns))
		for ((row = first_row; row < active_row; row++)); do
			output+="\033[${row};1H\033[2K"
		done
		for ((ix = 0; ix < SETUP_PROGRESS_TOTAL; ix++)); do
			setup_progress_marker "${SETUP_PROGRESS_STATES[ix]:-pending}"
			row=$((first_row + ix / columns))
			column=$((1 + (ix % columns) * cell_width))
			printf -v line '  %s%s %.*s' "$SETUP_PROGRESS_MARKER" "$SETUP_PROGRESS_RESET" \
				"$((cell_width - 5))" "${SETUP_PROGRESS_LABELS[ix]}"
			output+="\033[${row};${column}H${line}"
		done
	fi

	setup_progress_marker "$SETUP_PROGRESS_STATE"
	elapsed=$SETUP_PROGRESS_STEP_ELAPSED
	if [ "$SETUP_PROGRESS_STATE" = running ]; then
		elapsed=$((SECONDS - SETUP_PROGRESS_STEP_STARTED))
	fi
	printf -v line '  %s%s %.*s  %d:%02d' "$SETUP_PROGRESS_MARKER" "$SETUP_PROGRESS_RESET" \
		"$((SETUP_PROGRESS_COLUMNS - 15))" "${SETUP_PROGRESS_LABELS[SETUP_PROGRESS_STEP]}" \
		"$((elapsed / 60))" "$((elapsed % 60))"
	setup_progress_summary
	setup_progress_write "${output}\033[${active_row};1H\033[2K${line}\033[${SETUP_PROGRESS_ROWS};1H\033[2K${SETUP_PROGRESS_SUMMARY}\0338"
}

setup_progress_begin_step() {
	SETUP_PROGRESS_STEP=$SETUP_PROGRESS_CURRENT
	SETUP_PROGRESS_STATE=running
	SETUP_PROGRESS_STATES[SETUP_PROGRESS_STEP]=running
	SETUP_PROGRESS_STEP_STARTED=$SECONDS
	SETUP_PROGRESS_STEP_ELAPSED=0
	if [ "$SETUP_PROGRESS_ENABLED" -ne 1 ]; then
		return 0
	fi

	if setup_progress_layout; then
		setup_progress_render 1
	fi
	(
		local parent_pid=$$ last_refresh=$SECONDS moved=0
		SETUP_PROGRESS_LAYOUT_CHANGED=0
		# Only the refresher knows where it placed the footer after a resize.
		trap 'if [ "$moved" -eq 1 ] || [ "$SETUP_PROGRESS_LAYOUT_CHANGED" -eq 1 ]; then setup_progress_restore; fi; exit 0' TERM
		while kill -0 "$parent_pid" 2>/dev/null; do
			sleep 0.2
			if [ "$last_refresh" -ne "$SECONDS" ]; then
				last_refresh=$SECONDS
				if setup_progress_layout; then
					if [ "$SETUP_PROGRESS_LAYOUT_CHANGED" -eq 1 ]; then
						moved=1
					fi
					setup_progress_render "$SETUP_PROGRESS_LAYOUT_CHANGED"
				fi
			fi
		done
	) </dev/null >/dev/null 2>&1 &
	SETUP_PROGRESS_REFRESH_PID=$!
}

setup_progress_stop_refresh() {
	if [ -z "$SETUP_PROGRESS_REFRESH_PID" ]; then
		return 0
	fi
	kill "$SETUP_PROGRESS_REFRESH_PID" 2>/dev/null || true
	wait "$SETUP_PROGRESS_REFRESH_PID" 2>/dev/null || true
	# A setup function runs in a subshell and cannot wait for the renderer.
	while kill -0 "$SETUP_PROGRESS_REFRESH_PID" 2>/dev/null; do
		sleep 0.05
	done
	SETUP_PROGRESS_REFRESH_PID=""
}

setup_progress_complete_step() {
	setup_progress_stop_refresh
	SETUP_PROGRESS_STATE="done"
	if [ "$1" -ne 0 ]; then
		SETUP_PROGRESS_STATE=failed
		SETUP_PROGRESS_FAILED=$((SETUP_PROGRESS_FAILED + 1))
	fi
	SETUP_PROGRESS_STATES[SETUP_PROGRESS_STEP]=$SETUP_PROGRESS_STATE
	SETUP_PROGRESS_STEP_ELAPSED=$((SECONDS - SETUP_PROGRESS_STEP_STARTED))
	SETUP_PROGRESS_CURRENT=$((SETUP_PROGRESS_CURRENT + 1))
	if [ "$SETUP_PROGRESS_ENABLED" -eq 1 ] && setup_progress_layout 1; then
		setup_progress_render 1
	fi
}

setup_progress_pause() {
	setup_progress_stop_refresh
	setup_progress_restore
}

setup_progress_finish() {
	local refreshing=$SETUP_PROGRESS_REFRESH_PID

	setup_progress_stop_refresh
	# The refresher may have resized the footer while the step was running.
	if { [ "$SETUP_PROGRESS_PINNED" -eq 1 ] || [ -n "$refreshing" ]; } &&
		setup_progress_layout; then
		setup_progress_summary
		setup_progress_restore
		setup_progress_write "$SETUP_PROGRESS_SUMMARY"$'\n'
	fi
	setup_progress_restore
	SETUP_PROGRESS_ENABLED=0
}

setup_progress_interrupt() {
	setup_progress_finish
	exit "$1"
}

setup_progress_install_traps() {
	trap 'setup_progress_finish; stop_sudo_keepalive' EXIT
	trap 'setup_progress_interrupt 129' HUP
	trap 'setup_progress_interrupt 130' INT
	trap 'setup_progress_interrupt 143' TERM
}
