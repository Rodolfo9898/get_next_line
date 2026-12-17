#!/bin/bash
# Mandatory checks (get_next_line.c, get_next_line_utils.c, get_next_line.h). Exit status: the number of failed checks.
# bonus.sh runs mandatory_checks again, on the bonus build.

# What the bonus build must do too (the body is not indented: its strings stay as they were).
mandatory_checks() {
ui_section "the files of the subject"
for f in sources/get_next_line.c sources/get_next_line_utils.c include/get_next_line.h; do
	[ -f "$ROOT/$f" ]
	check $? "$(basename "$f") exists ($f)"
done
ui_skip "the subject wants the three files at the root of the repository: the project keeps them in sources/ and include/ (cc ... -I include sources/*.c)"
ui_skip "get_next_line_bonus.h and get_next_line_utils_bonus.c: not in the project, the bonus is get_next_line_bonus.c plus the shared files (see tests/bonus.sh)"
cat >"$WORK/proto.c" <<'EOF'
#include "get_next_line.h"
#include "get_next_line.h"

char	*(*g_proto)(int) = get_next_line;

int	main(void)
{
	return (g_proto == 0);
}
EOF
cc -Wall -Wextra -Werror -I "$ROOT/include" -c "$WORK/proto.c" -o "$WORK/proto.o" 2>"$WORK/proto.log"
check $? "the header declares char *get_next_line(int fd), and can be included twice"

ui_section "compiling: cc -Wall -Wextra -Werror -D BUFFER_SIZE=n (and without it)"
for n in default $SIZES; do
	build_objs "$PART" "$n"
	check $? "the sources compile with $([ "$n" = default ] || echo "-D BUFFER_SIZE=$n")$([ "$n" != default ] || echo "no -D BUFFER_SIZE at all")"
done
prog_for "$PART" default gnl_cat
run_case path "$PROG" "$WORK/fx/nonl"
{ [ "$CODE" -eq 0 ] && cmp -s "$WORK/fx/nonl" "$WORK/got"; }
check $? "built without -D BUFFER_SIZE (the default one), it reads a file"

ui_section "what is forbidden or limited"
! [ -e "$ROOT/libft" ] && ! grep -rqE 'libft|(^|[^a-z_])ft_[a-z_]+' "$ROOT/sources" "$ROOT/include"
check $? "no libft: no libft folder, no ft_ function, no libft include"
! grep -rqw lseek "$ROOT/sources" "$ROOT/include" && ! undefined_symbols "$PART" | grep -qx lseek
check $? "no lseek"
! data_symbols "$PART" | awk '$1 ~ /^[BCDGRSV]$/ { found = 1 } END { exit !found }'
check $? "no global variable (no external data symbol in the objects)"
[ "$(data_symbols "$PART" | awk '$1 ~ /^[bd]$/ && $2 !~ /^(ltmp|l_|\.L)/' | wc -l | tr -d ' ')" -le 1 ]
check $? "at most one static variable (nm: $(data_symbols "$PART" | awk '$1 ~ /^[bd]$/ && $2 !~ /^(ltmp|l_|\.L)/ { printf "%s ", $2 }'))"
unexpected=$(undefined_symbols "$PART" | grep -vxE 'read|malloc|free|__stack_chk_fail|__stack_chk_guard')
DETAIL="also calls: $(echo "$unexpected" | tr '\n' ' ')"
[ -z "$unexpected" ]
check $? "the only external functions called are read, malloc and free (nm -u)"
! grep -rqE '\[[^]]*BUFFER_SIZE[^]]*\]|(^|[^a-z_])alloca *\(' "$ROOT/sources" "$ROOT/include"
check $? "no array of BUFFER_SIZE on the stack (and no alloca)"
if (ulimit -s 512) 2>/dev/null; then
	ui_pass "the programs below run with a 512 KB stack: a BUFFER_SIZE array on the stack would crash with 9999 and 10000000"
else
	ui_skip "ulimit -s cannot be lowered here: BUFFER_SIZE=9999 and 10000000 run with the normal stack (the grep above still looks for the array)"
fi

ui_section "no memory leak (valgrind or leaks)"
if [ -z "$LEAK_TOOL" ]; then
	ui_skip "neither valgrind nor leaks runs here: leak checks skipped (valgrind is in the Docker image: make docker-mandatory)"
else
	for n in $LEAK_SIZES; do
		prog_for "$PART" "$n" gnl_cat
		for f in $LEAK_FIXTURES; do
			leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: $f read to the end: nothing left" all "$WORK/fx/$f" "$PROG" -
		done
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: a file given by path, read to the end" all /dev/null "$PROG" "$WORK/fx/nonl"
	done
	for n in $LEAK_STOP_SIZES; do
		prog_for "$PART" "$n" gnl_cat
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: stopped after 1 line (the caller frees the lines; the stash stays reachable)" lost \
			"$WORK/fx/many" "$PROG" -n 1 -
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: stopped inside a very long line" lost "$WORK/fx/long_small" "$PROG" -n 1 -
		prog_for "$PART" "$n" gnl_err
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: invalid, closed and directory fds" all /dev/null "$PROG" "$WORK/err.file" "$WORK/err.dir" "$WORK/err.writable"
		prog_for "$PART" "$n" gnl_reopen
		leak_check "$LEAK_TOOL, BUFFER_SIZE=$n: a fd closed and reopened" lost /dev/null "$PROG" "$WORK/reopen.a" "$WORK/reopen.b"
	done
fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
	BONUS_MODE=0
	source "$(dirname "$0")/setup.sh"
	makefile_checks
write_drivers || { echo "cannot build the test programs" >&2; exit 1; }
make_fixtures
	mandatory_checks
ui_section "the Makefile: all, clean, fclean, re, no relink, flags"
proj="$WORK/proj"
mkdir -p "$proj"
cp -R "$ROOT/Makefile" "$ROOT/mk" "$ROOT/sources" "$ROOT/include" "$proj/"
(cd "$proj" && make) >"$WORK/make.log" 2>&1
[ $? -eq 0 ] && [ -f "$proj/get_next_line.a" ]
check $? "make builds get_next_line.a"
grep -q -e '-Wall -Wextra -Werror' "$WORK/make.log" && grep -q '^.\{0,12\}cc ' "$WORK/make.log"
check $? "make calls cc with -Wall -Wextra -Werror"
touch "$WORK/stamp"
sleep 1
(cd "$proj" && make) >"$WORK/make2.log" 2>&1
[ $? -eq 0 ] && [ -z "$(find "$proj/get_next_line.a" -newer "$WORK/stamp")" ]
check $? "a second make does not relink"
cc -I "$ROOT/include" "$WORK/drv/gnl_cat.o" "$proj/get_next_line.a" -o "$WORK/lib_cat" 2>"$WORK/lib.log"
check $? "get_next_line.a links with a main (cc main.c get_next_line.a)"
run_case path "$WORK/lib_cat" "$WORK/fx/many"
{ [ "$CODE" -eq 0 ] && cmp -s "$WORK/fx/many" "$WORK/got"; }
check $? "the program linked with get_next_line.a reads a file"
(cd "$proj" && make re) >"$WORK/make3.log" 2>&1
[ $? -eq 0 ] && [ -f "$proj/get_next_line.a" ]
check $? "make re rebuilds it"
(cd "$proj" && make clean) >"$WORK/make4.log" 2>&1
[ $? -eq 0 ] && [ -f "$proj/get_next_line.a" ] && [ ! -d "$proj/build" ]
check $? "make clean removes the objects and keeps the library"
(cd "$proj" && make fclean) >"$WORK/make5.log" 2>&1
[ $? -eq 0 ] && [ ! -e "$proj/get_next_line.a" ] && [ ! -d "$proj/build" ]
check $? "make fclean removes the library too"
(cd "$proj" && make BUFFER_SIZE=3) >"$WORK/make6.log" 2>&1
[ $? -eq 0 ] && grep -q -e '-D BUFFER_SIZE=3' "$WORK/make6.log"
check $? "make BUFFER_SIZE=3 builds with that size"
cc -I "$ROOT/include" "$WORK/drv/gnl_cat.o" "$proj/get_next_line.a" -o "$WORK/lib_cat" 2>"$WORK/lib.log"
run_case path "$WORK/lib_cat" "$WORK/fx/long_small"
{ [ "$CODE" -eq 0 ] && cmp -s "$WORK/fx/long_small" "$WORK/got"; }
check $? "that library reads a file with BUFFER_SIZE=3"

behaviour_checks "$PART"
	finish
fi
