#!/bin/bash
# The small C programs the tests link with the sources of get_next_line. Sourced by tests/setup.sh, which calls write_drivers:
# they are written into $WORK/src and compiled once into $WORK/drv/*.o (never committed).
#
#   gnl_cat    [-l] [-p] [-n N] FILE|-   prints every line (-l: only its length; -p: the file offset after the lines; -n: stop after N lines)
#   gnl_api    FILE CALLS                prints what each of the first CALLS calls returns, "..." with \n shown, or NULL
#   gnl_err    FILE DIR WRITABLE         calls with an invalid fd, a closed fd, a directory, a write-only fd, and shows the result
#   gnl_reopen A B [C]                   closes and reopens a fd (bonus: with a second fd alive, C)
#   gnl_multi  SCHEDULE IN OUT [IN OUT]  reads the IN files in the order of SCHEDULE (one digit = one file), writes each OUT

write_drivers() {
	mkdir -p "$WORK/src" "$WORK/drv"
	cat >"$WORK/src/gnl_cat.c" <<'EOF'
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "get_next_line.h"

int	main(int argc, char **argv)
{
	int		i;
	int		fd;
	int		ended;
	int		lengths;
	int		position;
	long	stop;
	long	count;
	char	*line;

	lengths = 0;
	position = 0;
	stop = -1;
	i = 1;
	while (i < argc - 1)
	{
		if (!strcmp(argv[i], "-l"))
			lengths = 1;
		else if (!strcmp(argv[i], "-p"))
			position = 1;
		else if (!strcmp(argv[i], "-n") && i + 1 < argc - 1)
			stop = atol(argv[++i]);
		else
			return (2);
		i++;
	}
	if (argc < 2)
		return (2);
	fd = 0;
	if (strcmp(argv[argc - 1], "-"))
		fd = open(argv[argc - 1], O_RDONLY);
	if (fd < 0)
		return (2);
	count = 0;
	ended = 0;
	while (!ended && (stop < 0 || count < stop))
	{
		line = get_next_line(fd);
		ended = (line == NULL);
		if (line && lengths)
			printf("%lu\n", (unsigned long)strlen(line));
		else if (line && !position)
			fwrite(line, 1, strlen(line), stdout);
		free(line);
		count++;
	}
	if (position)
		printf("%ld\n", (long)lseek(fd, 0, SEEK_CUR));
	if (ended && stop < 0 && !position && get_next_line(fd))
		return (3);
	return (0);
}
EOF
	cat >"$WORK/src/gnl_api.c" <<'EOF'
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "get_next_line.h"

static void	show(char *line)
{
	char	*p;

	if (!line)
	{
		puts("NULL");
		return ;
	}
	putchar('"');
	p = line;
	while (*p)
	{
		if (*p == '\n')
			fputs("\\n", stdout);
		else
			putchar(*p);
		p++;
	}
	puts("\"");
	free(line);
}

int	main(int argc, char **argv)
{
	int	fd;
	int	calls;

	if (argc != 3)
		return (2);
	fd = open(argv[1], O_RDONLY);
	if (fd < 0)
		return (2);
	calls = atoi(argv[2]);
	while (calls-- > 0)
		show(get_next_line(fd));
	close(fd);
	return (0);
}
EOF
	cat >"$WORK/src/gnl_err.c" <<'EOF'
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "get_next_line.h"

static void	show(const char *label, char *line)
{
	char	*p;

	printf("%s: ", label);
	if (!line)
	{
		puts("NULL");
		return ;
	}
	putchar('"');
	p = line;
	while (*p)
	{
		if (*p == '\n')
			fputs("\\n", stdout);
		else
			putchar(*p);
		p++;
	}
	puts("\"");
	free(line);
}

int	main(int argc, char **argv)
{
	int	fd;

	if (argc != 4)
		return (2);
	show("fd -1", get_next_line(-1));
	show("fd 1000, not open", get_next_line(1000));
	fd = open(argv[1], O_RDONLY);
	close(fd);
	show("closed fd", get_next_line(fd));
	fd = open(argv[1], O_RDONLY);
	show("first line", get_next_line(fd));
	close(fd);
	show("closed after a line", get_next_line(fd));
	fd = open(argv[2], O_RDONLY);
	show("directory", get_next_line(fd));
	show("directory again", get_next_line(fd));
	close(fd);
	fd = open(argv[3], O_WRONLY);
	show("write-only fd", get_next_line(fd));
	close(fd);
	fd = open(argv[1], O_RDONLY);
	show("file, line 1", get_next_line(fd));
	show("fd -1 in the middle", get_next_line(-1));
	show("file, line 2", get_next_line(fd));
	show("fd 1000 in the middle", get_next_line(1000));
	show("file, end", get_next_line(fd));
	close(fd);
	return (0);
}
EOF
	cat >"$WORK/src/gnl_reopen.c" <<'EOF'
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "get_next_line.h"

static void	show(char *line)
{
	char	*p;

	if (!line)
	{
		puts("NULL");
		return ;
	}
	putchar('"');
	p = line;
	while (*p)
	{
		if (*p == '\n')
			fputs("\\n", stdout);
		else
			putchar(*p);
		p++;
	}
	puts("\"");
	free(line);
}

static void	drain(int fd)
{
	char	*line;

	line = get_next_line(fd);
	while (line)
	{
		show(line);
		line = get_next_line(fd);
	}
	show(NULL);
}

static void	same(int a, int b)
{
	printf("same fd: %s\n", a == b ? "yes" : "no");
}

static int	with_two_files(char **argv)
{
	int	a;
	int	b;

	a = open(argv[1], O_RDONLY);
	drain(a);
	close(a);
	b = open(argv[2], O_RDONLY);
	same(a, b);
	drain(b);
	close(b);
	a = open(argv[1], O_RDONLY);
	show(get_next_line(a));
	close(a);
	show(get_next_line(a));
	b = open(argv[2], O_RDONLY);
	same(a, b);
	drain(b);
	close(b);
	return (0);
}

static int	with_a_third(char **argv)
{
	int	a;
	int	b;
	int	c;

	c = open(argv[3], O_RDONLY);
	a = open(argv[1], O_RDONLY);
	show(get_next_line(c));
	show(get_next_line(a));
	close(a);
	show(get_next_line(a));
	b = open(argv[2], O_RDONLY);
	same(a, b);
	show(get_next_line(b));
	show(get_next_line(c));
	show(get_next_line(b));
	show(get_next_line(c));
	show(get_next_line(c));
	show(get_next_line(b));
	close(b);
	close(c);
	return (0);
}

int	main(int argc, char **argv)
{
	if (argc == 3)
		return (with_two_files(argv));
	if (argc == 4)
		return (with_a_third(argv));
	return (2);
}
EOF
	cat >"$WORK/src/gnl_multi.c" <<'EOF'
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "get_next_line.h"

#define MAX_FILES 10

static int		g_fd[MAX_FILES];
static FILE		*g_out[MAX_FILES];
static int		g_done[MAX_FILES];

static int	step(int i)
{
	char	*line;

	line = get_next_line(g_fd[i]);
	if (line)
	{
		fwrite(line, 1, strlen(line), g_out[i]);
		free(line);
		return (0);
	}
	g_done[i] = 1;
	line = get_next_line(g_fd[i]);
	if (line)
	{
		free(line);
		return (3);
	}
	return (0);
}

static int	open_all(int files, char **argv)
{
	int	i;

	i = 0;
	while (i < files)
	{
		g_fd[i] = 0;
		if (strcmp(argv[2 + 2 * i], "-"))
			g_fd[i] = open(argv[2 + 2 * i], O_RDONLY);
		g_out[i] = fopen(argv[3 + 2 * i], "w");
		if (g_fd[i] < 0 || !g_out[i])
			return (4);
		i++;
	}
	return (0);
}

int	main(int argc, char **argv)
{
	int		files;
	int		i;
	int		drain;
	int		status;
	size_t	p;

	if (argc < 4 || argc % 2 || (argc - 2) / 2 > MAX_FILES)
		return (2);
	files = (argc - 2) / 2;
	status = open_all(files, argv);
	drain = argv[1][strlen(argv[1]) - 1] != '!';
	p = 0;
	while (!status && argv[1][p] >= '0' && argv[1][p] <= '9')
	{
		i = argv[1][p++] - '0';
		if (i < files && !g_done[i])
			status = step(i);
	}
	i = 0;
	while (!status && drain && i < files)
	{
		while (!status && !g_done[i])
			status = step(i);
		i++;
	}
	i = 0;
	while (i < files)
		fclose(g_out[i++]);
	return (status);
}
EOF
	for name in gnl_cat gnl_api gnl_err gnl_reopen gnl_multi; do
		cc -Wall -Wextra -Werror -g -I "$ROOT/include" -c "$WORK/src/$name.c" -o "$WORK/drv/$name.o" || return 1
	done
}
