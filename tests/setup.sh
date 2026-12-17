#!/bin/bash
# Shared helpers, sourced by tests/mandatory.sh (BONUS_MODE=0) and tests/bonus.sh
# (BONUS_MODE=1), as make and make bonus build the project with -D BONUS_MODE:
# BONUS_MODE chooses the program the checks run. Run from the root of the
# repository. This first part is the same in every project; the helpers of the
# project follow it.

. "$(dirname "${BASH_SOURCE[0]}")/ui.sh"
. "$(dirname "${BASH_SOURCE[0]}")/makefile.sh"
# Bytes, not characters: the same results whatever the locale.
export LC_ALL=C

BONUS_MODE=${BONUS_MODE:-0}
PART=mandatory
[ "$BONUS_MODE" -eq 1 ] && PART=bonus
FAILS=0
DETAIL=
DETAIL_VAR=

check() { # $1 = condition result (0 = ok), $2 = description; a failure shows DETAIL, or else the variable DETAIL_VAR names
	if [ "$1" -eq 0 ]; then
		ui_pass "$2"
	else
		ui_fail "$2"
		local detail=${DETAIL:-${DETAIL_VAR:+${!DETAIL_VAR}}}
		[ -z "$detail" ] || printf '%s\n' "$detail" | head -12 | sed 's/^/        | /'
		FAILS=$((FAILS + 1))
	fi
	DETAIL=
}

skip() { # $1 = the check, $2 = why it cannot run
	ui_skip "$1${2:+: $2}"
}

finish() { # $1 = a note for the summary (optional): the summary, then the exit status
	ui_summary "$PART" "$FAILS" "${1:-}"
	exit "$((FAILS > 255 ? 255 : FAILS))"
}

# bonus.sh runs the mandatory checks again on the bonus build (the same code,
# compiled with -D BONUS_MODE=1, must still pass them), unless the project sets
# RERUN_MANDATORY to why not (its bonus is another program).
rerun_mandatory() {
	if [ -n "${RERUN_MANDATORY:-}" ]; then
		skip "the mandatory checks on the bonus build" "$RERUN_MANDATORY"
		return
	fi
	mandatory_checks
}

# ---- the helpers of the project ----
# The helpers of get_next_line. They run on macOS (bash 3.2, BSD tools, clang) and on Linux (gcc),
# from any folder. Nothing is committed: the C programs of tests/helpers/drivers.sh, the fixtures and the builds live in test_out/work.XXXXXX,
# removed when every check passed (kept otherwise, to look at the files).
# 
# The programs are linked with the SOURCES of the project (sources/*.c), once per BUFFER_SIZE and per build (mandatory, or bonus:
# -D BONUS_MODE=1), so each size is also a "compiles with -Wall -Wextra -Werror" check. The reference of every check is the fixture
# itself: what the program prints is compared with `cmp`, byte for byte, with the file it read.

. "$(dirname "${BASH_SOURCE[0]}")/helpers/drivers.sh"

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
OUT="$ROOT/test_out"
DETAIL=
SIZES="1 2 3 42 9999 10000000"
CFLAGS_TEST="-Wall -Wextra -Werror -g"
mkdir -p "$OUT"
rm -rf "$OUT"/work.*
WORK=$(mktemp -d "$OUT/work.XXXXXX")
trap '[ "$FAILS" -ne 0 ] || rm -rf "$WORK"' EXIT

# check_bad DESC SIZES [MORE]: a check that passes when SIZES, the BUFFER_SIZEs that failed, is empty.
check_bad() {
	if [ -z "$2" ]; then
		check 0 "$1"
	else
		DETAIL="fails with BUFFER_SIZE:$2${3:+. $3}${DETAIL:+. $DETAIL}"
		check 1 "$1"
	fi
}

size_of() { wc -c <"$1" | tr -d ' '; } # No wc -c alone: BSD pads the number with spaces.

# $1 = seconds, the rest = the command: its stdin and stdout are the caller's. It runs with a 512 KB stack (a program that puts a
# BUFFER_SIZE array on the stack crashes with BUFFER_SIZE=10000000, and with 9999 too, when it is 8 MB or less) and is killed
# (status 137) when it takes longer. A background command would read /dev/null instead of our stdin: hence <&0.
run_limited() {
	local seconds=$1 pid watchdog code
	shift
	( ulimit -s 512 2>/dev/null; exec "$@" ) <&0 &
	pid=$!
	( i=0; while [ "$i" -lt "$seconds" ] && kill -0 "$pid" 2>/dev/null; do sleep 1; i=$((i + 1)); done; kill -9 "$pid" ) >/dev/null 2>&1 &
	watchdog=$!
	wait "$pid" 2>/dev/null
	code=$?
	kill "$watchdog" 2>/dev/null
	wait "$watchdog" 2>/dev/null
	return "$code"
}

# build_objs MODE SIZE: the three sources compiled with -D BUFFER_SIZE=SIZE ("default": no -D), into $WORK/obj/MODE.SIZE/.
# MODE is mandatory, or bonus (-D BONUS_MODE=1). The compiler's messages are in $WORK/obj/MODE.SIZE.log.
build_objs() {
	local dir="$WORK/obj/$1.$2" extra= src
	[ -f "$dir/.done" ] && return 0
	mkdir -p "$dir"
	[ "$2" = default ] || extra="-D BUFFER_SIZE=$2"
	[ "$1" = mandatory ] || extra="$extra -D BONUS_MODE=1"
	for src in "$ROOT"/sources/*.c; do
		# shellcheck disable=SC2086
		cc $CFLAGS_TEST $extra -I "$ROOT/include" -c "$src" -o "$dir/$(basename "${src%.c}").o" 2>>"$dir.log" || return 1
	done
	touch "$dir/.done"
}

# prog_for MODE SIZE DRIVER: sets PROG, the driver linked with the objects of build_objs (built when missing).
prog_for() {
	PROG="$WORK/bin/$1.$2.$3"
	[ -x "$PROG" ] && return 0
	build_objs "$1" "$2" || return 1
	mkdir -p "$WORK/bin"
	cc "$WORK/obj/$1.$2"/*.o "$WORK/drv/$3.o" -o "$PROG" 2>>"$WORK/bin/link.log"
}

# run_case FEED PROG INPUT [options]: runs the gnl_cat driver, its output in $WORK/got, its status in CODE. FEED is how it gets
# INPUT: path (a regular file), redirect (< INPUT on its standard input), pipe (cat INPUT | ).
run_case() {
	local feed=$1 prog=$2 input=$3
	shift 3
	case $feed in
	path) run_limited 120 "$prog" "$@" "$input" >"$WORK/got" 2>"$WORK/err" ;;
	redirect) run_limited 120 "$prog" "$@" - <"$input" >"$WORK/got" 2>"$WORK/err" ;;
	pipe) cat "$input" | run_limited 120 "$prog" "$@" - >"$WORK/got" 2>"$WORK/err" ;;
	esac
	CODE=$?
}

# sizes_expect MODE FEED DESC EXPECTED INPUT [options]: for every BUFFER_SIZE, the driver reads INPUT and prints EXPECTED, byte for byte.
sizes_expect() {
	local mode=$1 feed=$2 desc=$3 expected=$4 input=$5 n bad=
	shift 5
	for n in $SIZES; do
		if ! prog_for "$mode" "$n" gnl_cat; then
			bad="$bad $n(does not build)"
		else
			run_case "$feed" "$PROG" "$input" "$@"
			if [ "$CODE" -ne 0 ] || ! cmp -s "$expected" "$WORK/got"; then
				bad="$bad $n"
				DETAIL="BUFFER_SIZE=$n: exit status $CODE, expected $(size_of "$expected") bytes, got $(size_of "$WORK/got") (first difference: $(cmp "$expected" "$WORK/got" 2>&1 | head -n 1))"
			fi
		fi
	done
	check_bad "$desc" "$bad"
}

same_as_file() { sizes_expect "$1" path "$2" "$3" "$3"; } # $1 mode, $2 description, $3 file: printing every line gives the file back

# api_expect MODE DESC CONTENT CALLS EXPECTED: the first CALLS results for a file with CONTENT (a printf format), for every BUFFER_SIZE.
api_expect() {
	local mode=$1 desc=$2 n bad=
	# shellcheck disable=SC2059
	printf "$3" >"$WORK/api.in"
	printf '%s\n' "${@:5}" >"$WORK/api.exp"
	for n in $SIZES; do
		prog_for "$mode" "$n" gnl_api || { bad="$bad $n"; continue; }
		run_limited 60 "$PROG" "$WORK/api.in" "$4" >"$WORK/got" 2>/dev/null
		{ [ $? -eq 0 ] && cmp -s "$WORK/api.exp" "$WORK/got"; } || bad="$bad $n"
	done
	check_bad "$desc" "$bad" "the last output is in $WORK/got"
}

# xs COUNT CHAR: COUNT times CHAR, no newline. LC_ALL=C: BSD tr does not take \0 in a UTF-8 locale.
xs() {
	[ "$1" -le 0 ] || head -c "$1" /dev/zero | tr '\0' "$2"
}

# boundary_file BUFFER_SIZE FINAL_NEWLINE(1|0) FILE: lines whose length is just below, equal to and just above BUFFER_SIZE
# (and twice it, when that is small), each made of another letter, so that a line cut at the wrong place shows.
boundary_file() {
	local n=$1 len i=0 letters=abcdefghijklmnop lens
	lens="$((n - 1)) $n $((n + 1))"
	[ "$n" -ge 100000 ] || lens="$lens $((2 * n - 1)) $((2 * n)) $((2 * n + 1))"
	: >"$3"
	for len in $lens; do
		xs "$len" "${letters:$i:1}" >>"$3"
		printf '\n' >>"$3"
		i=$((i + 1))
	done
	[ "$2" -eq 1 ] || { head -c $(($(size_of "$3") - 1)) "$3" >"$3.cut" && mv "$3.cut" "$3"; }
}

# boundary_check MODE DESC FINAL_NEWLINE: the file of boundary_file, made for each BUFFER_SIZE, comes back unchanged.
boundary_check() {
	local mode=$1 n bad=
	for n in $SIZES; do
		boundary_file "$n" "$3" "$WORK/boundary"
		prog_for "$mode" "$n" gnl_cat || { bad="$bad $n"; continue; }
		run_case path "$PROG" "$WORK/boundary"
		{ [ "$CODE" -eq 0 ] && cmp -s "$WORK/boundary" "$WORK/got"; } || bad="$bad $n"
	done
	rm -f "$WORK/boundary"
	check_bad "$2" "$bad"
}

# The symbols of the objects of build_objs: data_symbols prints "type name" of the variables, undefined_symbols the names the code calls.
data_symbols() { # $1 = mode
	local o
	for o in "$WORK/obj/$1.42"/*.o; do nm "$o"; done | awk 'NF == 3 { print $2, $3 }'
}
undefined_symbols() { # $1 = mode; the names no object defines (the functions of the project are not external); macOS puts a _ before every name
	local o
	for o in "$WORK/obj/$1.42"/*.o; do nm "$o"; done | awk '
		$(NF - 1) == "U" { used[$NF] = 1 }
		$(NF - 1) ~ /^[Tt]$/ { defined[$NF] = 1 }
		END { for (name in used) if (!(name in defined)) print name }' | sed 's/^_\([^_]\)/\1/' | sort -u
}

make_fixtures() {
	local fx="$WORK/fx"
	mkdir -p "$fx"
	printf 'hello\nworld\n' >"$fx/basic"
	printf 'first\nsecond\nlast line, no final newline' >"$fx/nonl"
	printf 'abc' >"$fx/one_nonl"
	printf 'abc\n' >"$fx/one_nl"
	: >"$fx/empty"
	printf '\n\n\n\n\n' >"$fx/newlines"
	printf '\n' >"$fx/one_newline"
	printf '\n\nx\n\n' >"$fx/blank_mix"
	printf 'a\n\n' >"$fx/blank_end"
	printf 'one\r\ntwo\r\n\r\n' >"$fx/crlf"
	{ xs 1048576 x; } >"$fx/long_nonl"
	{ xs 1048576 x; printf '\nshort\n'; xs 300000 y; printf '\n'; } >"$fx/long_nl"
	{ xs 100000 z; printf '\nshort\n'; xs 100000 w; printf '\n'; } >"$fx/long_small"
	awk 'BEGIN {
		srand(7); s = "abcdefghijklmnopqrstuvwxyz0123456789 "
		for (i = 1; i <= 5000; i++) {
			len = int(rand() * 120); line = ""
			for (j = 0; j < len; j++) line = line substr(s, 1 + int(rand() * 37), 1)
			if (i < 5000) print line; else printf "%s", line
		}
	}' >"$fx/many"
	printf 'ab\000cd\nef\n\000\000\n' >"$fx/nul_inside"
	printf 'xy\000' >"$fx/nul_end"
	printf '\000\000\000' >"$fx/nul_only"
	head -c 100000 /dev/urandom >"$fx/random_binary"
}

# The leak tool: valgrind where it works (Linux, the Docker image), else the leaks tool of macOS. Valgrind can be installed on a Mac
# and still not run there: hence the probe.
LEAK_TOOL=
if command -v valgrind >/dev/null && valgrind -q /bin/true >/dev/null 2>&1; then
	LEAK_TOOL=valgrind
elif command -v leaks >/dev/null; then
	LEAK_TOOL=leaks
fi

# valgrind is fast, so it runs every combination; `leaks` takes about 6 seconds per run, so on macOS a smaller set is run.
if [ "$LEAK_TOOL" = valgrind ]; then
	LEAK_SIZES="1 3 42 9999 10000000"
	LEAK_FIXTURES="basic nonl empty newlines long_small many"
	LEAK_STOP_SIZES="3 42"
else
	LEAK_SIZES="1 42"
	LEAK_FIXTURES="nonl many"
	LEAK_STOP_SIZES="3"
fi

# leak_check DESC KIND INPUT COMMAND...: INPUT is the stdin of the command. KIND is all (valgrind: not a byte in use at exit, so what is
# still reachable counts: the program read everything, and the stash must be gone) or lost (the caller stopped early: the stash is still
# reachable through the static variable, which is not a leak, but nothing may be lost). leaks only reports what is no longer reachable.
leak_check() {
	local desc=$1 kind=$2 input=$3 code
	shift 3
	if [ "$LEAK_TOOL" = valgrind ]; then
		local kinds=all
		[ "$kind" = all ] || kinds=definite,indirect,possible
		valgrind -q --leak-check=full --show-leak-kinds=all --errors-for-leak-kinds=$kinds --error-exitcode=99 \
			--log-file="$WORK/leak.log" "$@" <"$input" >/dev/null 2>&1
	else
		leaks --atExit -- "$@" <"$input" >"$WORK/leak.log" 2>&1
	fi
	code=$?
	[ "$code" -eq 0 ] || DETAIL="$LEAK_TOOL says status $code, see $WORK/leak.log"
	check $code "$desc"
}

# The checks of the behaviour that both builds must have. MODE is mandatory, or bonus (the bonus build, used on one fd, must behave as
# the mandatory one).
behaviour_checks() {
	local mode=$1 fx="$WORK/fx" n bad= count expect

	ui_section "$mode: prototype and return value"
	api_expect "$mode" "each call returns the next line with its \\n" 'ab\ncd\nef\n' 4 '"ab\n"' '"cd\n"' '"ef\n"' NULL
	api_expect "$mode" "a last line without \\n comes back without one" 'ab\ncd' 3 '"ab\n"' '"cd"' NULL
	api_expect "$mode" "a single line without \\n" 'abc' 2 '"abc"' NULL
	api_expect "$mode" "empty lines come back as \"\\n\"" 'one\n\ntwo\n' 4 '"one\n"' '"\n"' '"two\n"' NULL
	api_expect "$mode" "an empty file: NULL" '' 1 NULL
	api_expect "$mode" "NULL at the end of the file, and again on the next calls" 'x\n' 4 '"x\n"' NULL NULL NULL
	api_expect "$mode" "a file of one newline: \"\\n\", then NULL" '\n' 3 '"\n"' NULL NULL

	ui_section "$mode: a file, line by line, byte for byte (the file itself is the reference)"
	same_as_file "$mode" "two lines, both ending in \\n" "$fx/basic"
	same_as_file "$mode" "a last line without a final newline" "$fx/nonl"
	same_as_file "$mode" "one line without a final newline" "$fx/one_nonl"
	same_as_file "$mode" "one line with its newline" "$fx/one_nl"
	same_as_file "$mode" "an empty file prints nothing" "$fx/empty"
	same_as_file "$mode" "a file with only newlines" "$fx/newlines"
	same_as_file "$mode" "a file with a single newline" "$fx/one_newline"
	same_as_file "$mode" "empty lines at the start, in the middle and at the end" "$fx/blank_mix"
	same_as_file "$mode" "a file ending in two newlines" "$fx/blank_end"
	same_as_file "$mode" "\\r is an ordinary byte (CRLF)" "$fx/crlf"
	same_as_file "$mode" "5000 lines of 0 to 119 characters, no final newline" "$fx/many"

	ui_section "$mode: lines of the size of BUFFER_SIZE, and many times bigger"
	boundary_check "$mode" "lines of BUFFER_SIZE-1, BUFFER_SIZE, BUFFER_SIZE+1 (and twice it) characters" 1
	boundary_check "$mode" "the same, without the final newline" 0
	same_as_file "$mode" "a line of 1 MiB with no newline" "$fx/long_nonl"
	same_as_file "$mode" "a line of 1 MiB, then a short one, then 300000 characters" "$fx/long_nl"

	ui_section "$mode: binary data (undefined in the subject)"
	# The line is a C string, so a NUL ends it for the caller; the lines are still cut at \n, so nothing is lost or repeated.
	printf '2\n3\n0\n' >"$WORK/exp"
	sizes_expect "$mode" path "NUL inside a line: the line is cut at \\n, the string ends at the NUL ('ab\\0cd\\n' has length 2)" \
		"$WORK/exp" "$fx/nul_inside" -l
	printf '2\n' >"$WORK/exp"
	sizes_expect "$mode" path "a NUL as the last byte, no newline: one line of length 2" "$WORK/exp" "$fx/nul_end" -l
	printf '0\n' >"$WORK/exp"
	sizes_expect "$mode" path "a file of only NUL bytes: one line, of length 0, then NULL" "$WORK/exp" "$fx/nul_only" -l
	count=$(tr -cd '\n' <"$fx/random_binary" | wc -c | tr -d ' ')
	[ "$(tail -c 1 "$fx/random_binary" | od -An -tx1 | tr -d ' \n')" = 0a ] || count=$((count + 1))
	for n in 1 42 9999; do
		prog_for "$mode" "$n" gnl_cat || { bad="$bad $n"; continue; }
		run_case path "$PROG" "$fx/random_binary" -l
		[ "$CODE" -eq 0 ] && [ "$(wc -l <"$WORK/got" | tr -d ' ')" -eq "$count" ] || bad="$bad $n"
	done
	check_bad "100000 random bytes: no crash, as many lines as newlines (+1 for a last line without one)" "$bad" "expected $count lines"

	ui_section "$mode: standard input, a pipe, and the position in the file"
	same_as_stdin "$mode" redirect "a file on the standard input"
	same_as_stdin "$mode" pipe "a pipe on the standard input"
	slow_pipe_check "$mode"
	prog_for "$mode" 42 gnl_cat
	"$PROG" - <&- >"$WORK/got" 2>&1
	{ [ $? -eq 0 ] && [ ! -s "$WORK/got" ]; }
	check $? "a closed standard input: NULL, no crash"
	read_little_check "$mode"

	ui_section "$mode: invalid fd, closed fd, read failing"
	errors_check "$mode"

	ui_section "$mode: a fd closed and opened again"
	reopen_check "$mode"
}

same_as_stdin() { # $1 mode, $2 feed (redirect|pipe), $3 description
	for f in basic nonl many long_small; do
		sizes_expect "$1" "$2" "$3: $f" "$WORK/fx/$f" "$WORK/fx/$f"
	done
	sizes_expect "$1" "$2" "$3: an empty input" "$WORK/fx/empty" "$WORK/fx/empty"
}

# A writer that is slower than the reader: read() returns what is there (not BUFFER_SIZE bytes) and a line comes in two pieces.
slow_pipe_check() {
	local n bad=
	printf 'one\ntwo\nthree' >"$WORK/exp"
	for n in 3 42; do
		prog_for "$1" "$n" gnl_cat || { bad="$bad $n"; continue; }
		{ printf 'one\ntw'; sleep 1; printf 'o\nthr'; sleep 1; printf 'ee'; } | run_limited 60 "$PROG" - >"$WORK/got" 2>/dev/null
		cmp -s "$WORK/exp" "$WORK/got" || bad="$bad $n"
	done
	check_bad "a slow pipe, lines arriving in pieces (BUFFER_SIZE 3 and 42)" "$bad"
}

# The subject: "try to read as little as possible each time". After the first line the offset of the file is at most that line plus
# one block (so not the whole file).
read_little_check() {
	local n bad= first
	awk 'BEGIN { for (i = 1; i <= 10000; i++) printf "line %05d of the file\n", i }' >"$WORK/little"
	first=$(head -n 1 "$WORK/little" | wc -c | tr -d ' ')
	for n in 1 2 3 42 9999; do
		prog_for "$1" "$n" gnl_cat || { bad="$bad $n"; continue; }
		run_case path "$PROG" "$WORK/little" -n 1 -p
		[ "$CODE" -eq 0 ] && [ "$(cat "$WORK/got")" -le $((first + n - 1)) ] || bad="$bad $n(offset $(cat "$WORK/got"))"
	done
	check_bad "reads as little as possible: after the first line, the file is read up to the end of its block only" "$bad" \
		"the offset must be at most $first + BUFFER_SIZE - 1"
}

errors_check() {
	local n bad=
	printf 'ok1\nok2\n' >"$WORK/err.file"
	: >"$WORK/err.writable"
	mkdir -p "$WORK/err.dir"
	printf '%s\n' 'fd -1: NULL' 'fd 1000, not open: NULL' 'closed fd: NULL' 'first line: "ok1\n"' 'closed after a line: NULL' \
		'directory: NULL' 'directory again: NULL' 'write-only fd: NULL' 'file, line 1: "ok1\n"' 'fd -1 in the middle: NULL' \
		'file, line 2: "ok2\n"' 'fd 1000 in the middle: NULL' 'file, end: NULL' >"$WORK/err.exp"
	for n in $SIZES; do
		prog_for "$1" "$n" gnl_err || { bad="$bad $n"; continue; }
		run_limited 60 "$PROG" "$WORK/err.file" "$WORK/err.dir" "$WORK/err.writable" >"$WORK/got" 2>/dev/null
		{ [ $? -eq 0 ] && cmp -s "$WORK/err.exp" "$WORK/got"; } || bad="$bad $n"
	done
	check_bad "an invalid fd (-1), a fd that is not open, a closed fd, a directory, a write-only fd: NULL, and the lines of a good fd are not lost" \
		"$bad" "got: $(tr '\n' '|' <"$WORK/got")"
	prog_for "$1" 3 gnl_cat
	run_case path "$PROG" "$WORK/err.dir"
	{ [ "$CODE" -eq 0 ] && [ ! -s "$WORK/got" ]; }
	check $? "read() failing (a directory as fd): NULL on the first call and on the next ones, no crash"
	build_objs_zero "$1"
}

# BUFFER_SIZE=0 is no size: the function returns NULL (the README says so) instead of looping or crashing.
build_objs_zero() {
	build_objs "$1" 0 && prog_for "$1" 0 gnl_cat || { check 1 "BUFFER_SIZE=0 compiles"; return; }
	run_case path "$PROG" "$WORK/fx/basic"
	{ [ "$CODE" -eq 0 ] && [ ! -s "$WORK/got" ]; }
	check $? "-D BUFFER_SIZE=0: NULL, no crash and no endless loop"
}

reopen_check() {
	local n bad=
	printf 'a1\na2\na3\n' >"$WORK/reopen.a"
	printf 'b1\nb2' >"$WORK/reopen.b"
	printf '%s\n' '"a1\n"' '"a2\n"' '"a3\n"' NULL 'same fd: yes' '"b1\n"' '"b2"' NULL '"a1\n"' NULL 'same fd: yes' '"b1\n"' '"b2"' NULL >"$WORK/reopen.exp"
	for n in $SIZES; do
		prog_for "$1" "$n" gnl_reopen || { bad="$bad $n"; continue; }
		run_limited 60 "$PROG" "$WORK/reopen.a" "$WORK/reopen.b" >"$WORK/got" 2>/dev/null
		{ [ $? -eq 0 ] && cmp -s "$WORK/reopen.exp" "$WORK/got"; } || bad="$bad $n"
	done
	check_bad "another file on the same fd number, after the first one was read to the end, or closed halfway and called once" \
		"$bad" "got: $(tr '\n' '|' <"$WORK/got")"
}
