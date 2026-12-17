#!/bin/bash
# Bonus checks (several fds at once, one static variable). Exit status: the number of failed checks.

BONUS_MODE=1
source "$(dirname "$0")/setup.sh"
source "$(dirname "$0")/mandatory.sh"

write_drivers || { echo "cannot build the test programs" >&2; exit 1; }
make_fixtures

rerun_mandatory

# multi_file I LINES WIDTH FINAL_NEWLINE(1|0) FILE: LINES lines of "m<I> line <J> " and up to WIDTH more characters.
multi_file() {
	awk -v id="$1" -v lines="$2" -v width="$3" -v nl="$4" 'BEGIN {
		pad = "0123456789abcdefghijklmnopqrstuvwxyz"
		for (j = 1; j <= lines; j++) {
			text = "m" id " line " j " "
			for (w = (j * 7) % (width + 1); w > 0; w--) text = text substr(pad, 1 + (w % 36), 1)
			if (j < lines || nl) print text; else printf "%s", text
		}
	}' >"$5"
}

make_multi_fixtures() {
	local m="$WORK/multi"
	mkdir -p "$m"
	multi_file 0 5 20 1 "$m/m0"
	: >"$m/m1"
	multi_file 2 12 30 0 "$m/m2"
	printf '\n\n\n' >"$m/m3"
	{ xs 5000 q; printf '\ntail\n'; } >"$m/m4"
	printf 'x' >"$m/m5"
	multi_file 6 30 90 1 "$m/m6"
	printf 'seven\n' >"$m/m7"
	multi_file 8 3 10 0 "$m/m8"
	multi_file 9 100 70 1 "$m/m9"
}

# schedule KIND FILES SEED: digits, each the file to read next. rr: 0 1 2 0 1 2...; reverse: 2 1 0 2 1 0...; random; burst: a random file
# several times in a row (a fd far ahead of the others).
schedule() {
	awk -v kind="$1" -v k="$2" -v seed="$3" 'BEGIN {
		srand(seed)
		if (kind == "rr") for (r = 0; r < 150; r++) for (i = 0; i < k; i++) printf "%d", i
		if (kind == "reverse") for (r = 0; r < 150; r++) for (i = k - 1; i >= 0; i--) printf "%d", i
		if (kind == "random") for (c = 0; c < 200 * k; c++) printf "%d", int(rand() * k)
		if (kind == "burst") for (c = 0; c < 60 * k; c++) { f = int(rand() * k); for (b = 1 + int(rand() * 5); b > 0; b--) printf "%d", f }
		printf "\n"
	}'
}

# multi_check DESC KIND SEED FILES...: FILES (names under $WORK/multi) are read through one fd each, in the order of the schedule, for
# every BUFFER_SIZE; the file each fd wrote must be the file it read. A file called - is the standard input, fed by a pipe from the
# file after it in the list (- m0: the stdin is m0).
multi_check() {
	local desc=$1 kind=$2 seed=$3 n bad= sched i f in
	shift 3
	sched=$(schedule "$kind" "$#" "$seed")
	for n in $SIZES; do
		prog_for bonus "$n" gnl_multi || { bad="$bad $n"; continue; }
		rm -f "$WORK"/multi/out.*
		run_multi "$sched" "$@"
		if [ "$CODE" -ne 0 ]; then
			bad="$bad $n"
			DETAIL="exit status $CODE"
			continue
		fi
		i=0
		for f in "$@"; do
			in="$WORK/multi/$f"
			[ "$f" != - ] || in="$WORK/multi/$STDIN_NAME"
			cmp -s "$in" "$WORK/multi/out.$i" || { bad="$bad $n"; DETAIL="the output of file $i ($f) differs from it ($(size_of "$in") bytes, got $(size_of "$WORK/multi/out.$i"))"; break; }
			i=$((i + 1))
		done
	done
	check_bad "$desc" "$bad"
}

# run_multi SCHEDULE FILES...: runs $PROG; sets CODE. A file called "-" reads $WORK/multi/$STDIN_NAME on its standard input (a pipe).
run_multi() {
	local sched=$1 i=0 f args=()
	shift
	for f in "$@"; do
		if [ "$f" = - ]; then args+=(-); else args+=("$WORK/multi/$f"); fi
		args+=("$WORK/multi/out.$i")
		i=$((i + 1))
	done
	if [ -n "${STDIN_NAME:-}" ]; then
		cat "$WORK/multi/$STDIN_NAME" | run_limited 120 "$PROG" "$sched" "${args[@]}" >/dev/null 2>"$WORK/err"
	else
		run_limited 120 "$PROG" "$sched" "${args[@]}" </dev/null >/dev/null 2>"$WORK/err"
	fi
	CODE=$?
}

ui_section "the files of the bonus"
[ -f "$ROOT/sources/get_next_line_bonus.c" ]
check $? "get_next_line_bonus.c exists (sources/get_next_line_bonus.c)"
ui_skip "get_next_line_bonus.h and get_next_line_utils_bonus.c: not in the project: the bonus is built from the same files with -D BONUS_MODE=1 (README, Algorithm)"

ui_section "compiling the bonus: cc -Wall -Wextra -Werror -D BONUS_MODE=1 -D BUFFER_SIZE=n"
for n in default $SIZES; do
	build_objs bonus "$n"
	check $? "the sources compile with -D BONUS_MODE=1 and $([ "$n" = default ] || echo "-D BUFFER_SIZE=$n")$([ "$n" != default ] || echo "the default BUFFER_SIZE")"
done

ui_section "what is forbidden or limited (the bonus build)"
! data_symbols bonus | awk '$1 ~ /^[BCDGRSV]$/ { found = 1 } END { exit !found }'
check $? "no global variable (no external data symbol in the objects)"
[ "$(data_symbols bonus | awk '$1 ~ /^[bd]$/ && $2 !~ /^(ltmp|l_|\.L)/' | wc -l | tr -d ' ')" -eq 1 ]
check $? "exactly one static variable (nm: $(data_symbols bonus | awk '$1 ~ /^[bd]$/ && $2 !~ /^(ltmp|l_|\.L)/ { printf "%s ", $2 }'))"
unexpected=$(undefined_symbols bonus | grep -vxE 'read|malloc|free|__stack_chk_fail|__stack_chk_guard')
DETAIL="also calls: $(echo "$unexpected" | tr '\n' ' ')"
[ -z "$unexpected" ]
check $? "the only external functions called are read, malloc and free (nm -u)"

ui_section "the Makefile: make bonus"
proj="$WORK/proj"
mkdir -p "$proj"
cp -R "$ROOT/Makefile" "$ROOT/mk" "$ROOT/sources" "$ROOT/include" "$proj/"
(cd "$proj" && make bonus) >"$WORK/make.log" 2>&1
[ $? -eq 0 ] && [ -f "$proj/get_next_line_bonus.a" ] && [ ! -e "$proj/get_next_line.a" ]
check $? "make bonus builds get_next_line_bonus.a (and only it)"
grep -q -e '-Wall -Wextra -Werror' "$WORK/make.log" && grep -q -e '-D BONUS_MODE=1' "$WORK/make.log"
check $? "make bonus calls cc with -Wall -Wextra -Werror and the bonus mode"
touch "$WORK/stamp"
sleep 1
(cd "$proj" && make bonus) >"$WORK/make2.log" 2>&1
[ $? -eq 0 ] && [ -z "$(find "$proj/get_next_line_bonus.a" -newer "$WORK/stamp")" ]
check $? "a second make bonus does not relink"
make_multi_fixtures
cc -I "$ROOT/include" "$WORK/drv/gnl_multi.o" "$proj/get_next_line_bonus.a" -o "$WORK/lib_multi" 2>"$WORK/lib.log"
check $? "get_next_line_bonus.a links with a main (cc main.c get_next_line_bonus.a)"
PROG="$WORK/lib_multi"
STDIN_NAME=
run_multi "$(schedule random 3 5)" m0 m6 m9
{ [ "$CODE" -eq 0 ] && cmp -s "$WORK/multi/m0" "$WORK/multi/out.0" && cmp -s "$WORK/multi/m6" "$WORK/multi/out.1" && cmp -s "$WORK/multi/m9" "$WORK/multi/out.2"; }
check $? "the program linked with get_next_line_bonus.a reads 3 files at once"
(cd "$proj" && make fclean) >"$WORK/make3.log" 2>&1
[ $? -eq 0 ] && [ ! -e "$proj/get_next_line_bonus.a" ]
check $? "make fclean removes get_next_line_bonus.a"

behaviour_checks bonus

ui_section "bonus: several fds at once, in turn, without mixing the lines"
STDIN_NAME=
multi_check "3 files, one line from each in turn (fd 3, 4, 5, 3, 4, 5...)" rr 1 m0 m2 m6
multi_check "4 files, in turn, the last fd first" reverse 1 m0 m2 m4 m6
multi_check "5 files, in a random order" random 11 m0 m3 m6 m8 m9
multi_check "7 files, in a random order" random 12 m0 m2 m3 m4 m6 m8 m9
multi_check "10 files, in turn" rr 1 m0 m1 m2 m3 m4 m5 m6 m7 m8 m9
multi_check "10 files, in a random order" random 13 m9 m8 m7 m6 m5 m4 m3 m2 m1 m0
multi_check "a fd read several times in a row, then the others (bursts)" burst 14 m9 m6 m4 m2 m0
multi_check "3 files: an empty one, one of a single line and a long one: two fds reach EOF first, and keep returning NULL" rr 1 m1 m7 m9
multi_check "files with no final newline, a single character, only newlines" rr 1 m2 m5 m3 m8
multi_check "the same file open on 2 fds: each has its own position" random 15 m6 m6
multi_check "a line of 5000 characters on one fd while the others go on" burst 16 m4 m9 m0
STDIN_NAME=m6
multi_check "the standard input (a pipe) with 2 files" random 17 - m0 m9
STDIN_NAME=

ui_section "bonus: a fd closed and opened again, with another fd alive"
n=
bad=
printf 'a1\na2\na3\n' >"$WORK/reopen.a"
printf 'b1\nb2' >"$WORK/reopen.b"
printf 'c1\nc2\nc3\n' >"$WORK/reopen.c"
printf '%s\n' '"c1\n"' '"a1\n"' NULL 'same fd: yes' '"b1\n"' '"c2\n"' '"b2"' '"c3\n"' NULL NULL >"$WORK/reopen3.exp"
for n in $SIZES; do
	prog_for bonus "$n" gnl_reopen || { bad="$bad $n"; continue; }
	run_limited 60 "$PROG" "$WORK/reopen.a" "$WORK/reopen.b" "$WORK/reopen.c" >"$WORK/got" 2>/dev/null
	{ [ $? -eq 0 ] && cmp -s "$WORK/reopen3.exp" "$WORK/got"; } || bad="$bad $n"
done
check_bad "fd A closed halfway and reopened as B while C goes on: B starts clean, C keeps its place" "$bad" "got: $(tr '\n' '|' <"$WORK/got")"

ui_section "no memory leak (valgrind or leaks)"
if [ -z "$LEAK_TOOL" ]; then
	ui_skip "neither valgrind nor leaks runs here: leak checks skipped (valgrind is in the Docker image: make docker-bonus)"
else
	for n in $LEAK_SIZES; do
		prog_for bonus "$n" gnl_multi
		sched=$(schedule random 5 21)
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: 5 files read in a random order, to the end" all /dev/null "$PROG" "$sched" \
			"$WORK/multi/m0" "$WORK/o0" "$WORK/multi/m2" "$WORK/o1" "$WORK/multi/m4" "$WORK/o2" "$WORK/multi/m6" "$WORK/o3" "$WORK/multi/m9" "$WORK/o4"
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: 10 files, one of them empty, to the end" all /dev/null "$PROG" "$(schedule rr 10 1)" \
			"$WORK/multi/m0" "$WORK/o0" "$WORK/multi/m1" "$WORK/o1" "$WORK/multi/m2" "$WORK/o2" "$WORK/multi/m3" "$WORK/o3" "$WORK/multi/m4" "$WORK/o4" \
			"$WORK/multi/m5" "$WORK/o5" "$WORK/multi/m6" "$WORK/o6" "$WORK/multi/m7" "$WORK/o7" "$WORK/multi/m8" "$WORK/o8" "$WORK/multi/m9" "$WORK/o9"
	done
	for n in $LEAK_STOP_SIZES; do
		prog_for bonus "$n" gnl_multi
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: 3 files, all stopped early (the stashes stay reachable)" lost /dev/null "$PROG" "012012!" \
			"$WORK/multi/m9" "$WORK/o0" "$WORK/multi/m4" "$WORK/o1" "$WORK/multi/m6" "$WORK/o2"
		prog_for bonus "$n" gnl_reopen
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: a fd closed and reopened, with another one alive" lost /dev/null "$PROG" \
			"$WORK/reopen.a" "$WORK/reopen.b" "$WORK/reopen.c"
		prog_for bonus "$n" gnl_err
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: invalid, closed and directory fds" all /dev/null "$PROG" "$WORK/err.file" "$WORK/err.dir" "$WORK/err.writable"
	done
fi

finish
