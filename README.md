*This project has been created as part of the 42 curriculum by rperez-t.*

# get_next_line

## Description

`get_next_line` is a C function that reads a file descriptor one line at a time:

```c
char	*get_next_line(int fd);
```

Each call returns the next line, including its terminating `\n`, except for a last line that does not end with one. The line is allocated with `malloc`, and the caller must `free` it. The function returns `NULL` when there is nothing left to read or when an error occurs (invalid fd, failed `read`, failed `malloc`). It works on regular files and on standard input.

The goal of the project is to learn about static variables, buffered reading with `read()`, and careful memory management. Only `read`, `malloc` and `free` are allowed.

The bonus version (`make bonus`) can read from several file descriptors at the same time, for example fd 3, then 4, then 3 again, without mixing up their lines. It still uses a single static variable.

## Instructions

With the Makefile:

```sh
make                    # builds get_next_line.a (mandatory part)
make bonus              # builds get_next_line_bonus.a (several fds at once)
make BUFFER_SIZE=42     # rebuild with another buffer size
make clean / fclean     # remove objects / objects and archives
make docker-mandatory   # tests/mandatory.sh on Linux, in Docker (see below)
make docker-bonus       # tests/bonus.sh on Linux, in Docker
make docker-shell       # a bash shell in the Docker image, both libraries built
make docker-build       # builds the image (the three rules above do it for you)
make docker-clean       # removes the image

cc -Wall -Wextra -Werror -I include main.c get_next_line.a
```

The output is coloured (`mk/colors.mk`): commands in green, errors in red, warnings in
yellow. `clean` and `fclean` say in blue what they remove, or warn in yellow when there
is nothing to remove.

Or compile the sources directly together with your own `main`:

```sh
# mandatory part
cc -Wall -Wextra -Werror -D BUFFER_SIZE=42 -I include sources/*.c main.c

# bonus part (several fds at once): the same files, built with BONUS_MODE=1
cc -Wall -Wextra -Werror -D BUFFER_SIZE=42 -D BONUS_MODE=1 -I include sources/*.c main.c
```

`BUFFER_SIZE` is the number of bytes asked from `read()` each time. It is optional and defaults to 42. A value of 0 or less makes the function return `NULL`.

The mandatory version keeps the bytes of only one fd at a time: calling it on another fd drops what was stored for the previous one, so read each fd to the end before switching. Use the bonus version to read several fds in turn.

Minimal `main.c`:

```c
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include "get_next_line.h"

int	main(int argc, char **argv)
{
	int		fd;
	char	*line;

	fd = 0;
	if (argc > 1)
		fd = open(argv[1], O_RDONLY);
	line = get_next_line(fd);
	while (line)
	{
		printf("%s", line);
		free(line);
		line = get_next_line(fd);
	}
	return (0);
}
```

### A terminal with everything installed: `make docker-shell`

`make docker-shell` installs every dependency of the project in a Docker image (build-essential, valgrind), then opens a bash terminal inside it, in the project, with both libraries already built. Only Docker is needed on this computer. From that terminal you can build, test and run the project as on a Linux machine that has everything installed:

```sh
make docker-shell        # on this computer: builds the image, opens the terminal
make && make bonus       # inside: build and run
bash tests/mandatory.sh  # inside: the tests
bash tests/bonus.sh
exit                     # leaves the terminal; the container is removed
```

The terminal works on a copy of the project taken when the image was built: after changing the sources on this computer, type `exit` and run `make docker-shell` again.

### Testing on Linux with Docker

The `Dockerfile` builds both libraries in Debian, from scratch and with the same flags (`-Wall -Wextra -Werror`), so the result does not depend on your machine. valgrind is installed there and the image runs the checks of `tests/` (see Tests below). `.dockerignore` keeps the objects, the archives and the `.buffer_size_*` stamp out of the image, so it never reuses a build made on your machine.

```sh
make docker-mandatory                                       # bash tests/mandatory.sh in the image
make docker-bonus                                           # bash tests/bonus.sh in the image
make docker-shell                                           # bash inside the image
make docker-build && docker run --rm get_next_line-test     # mandatory, then bonus
make docker-clean                                           # remove the image
```

Each rule rebuilds the image first, so it always builds the current sources. `make docker-mandatory` and `make docker-bonus` exit with the number of failed checks.

A plain `make` that fails also prints, in yellow, `dependencies missing: run make docker-shell to have them all inside the docker container` (`mk/hint.mk`). The build runs as always, in a second `make`, and its exit status is kept: the line only comes after its errors. Only the plain `make` does it: `make clean`, `make re`, any other rule (`make bonus` too), a Ctrl-C and a `make` inside the container print nothing extra. A mistake in your own code shows it too, so read the errors above it first. A project that builds this library with `make -C` stays quiet about it: only its own `make` says the line. `make docker-shell` gives a shell in the Linux image, with both libraries built.

## Tests

```sh
bash tests/mandatory.sh     # the mandatory part, here (macOS or Linux)
bash tests/bonus.sh         # the bonus: the same behaviour plus several fds at once
make docker-mandatory       # the same on Linux, with valgrind (Docker)
make docker-bonus
```

The exit status of each script is the number of failed checks. Nothing is committed but the scripts: `tests/helpers/drivers.sh` writes the small C
programs, `tests/setup.sh` the fixtures and the builds into `test_out/work.XXXXXX` (removed when everything passed). The programs are linked with
`sources/*.c` and `-D BUFFER_SIZE=n`, for n = 1, 2, 3, 42, 9999 and 10000000 (and with no `-D BUFFER_SIZE`), under a 512 KB stack, so a
`BUFFER_SIZE` array on the stack would crash. What a program prints is compared with `cmp` with the file it read: the file is the reference.

- **Mandatory:** the files and the prototype; the compile line with `-Wall -Wextra -Werror`; no libft, no `lseek`, no global variable, at most one
  static variable, only `read`, `malloc` and `free` called (`nm`); the Makefile (`all`, `clean`, `fclean`, `re`, no relink, `BUFFER_SIZE=`, linking
  `get_next_line.a`); each return value (the line with its `\n`, a last line without one, an empty file, only newlines, `NULL` at the end and on the
  following calls); lines of `BUFFER_SIZE-1`, `BUFFER_SIZE`, `BUFFER_SIZE+1` characters and a line of 1 MiB; binary data; a file, a file on the standard
  input, a pipe (also a slow one) and a closed standard input; reading as little as possible (the file offset after the first line); an invalid fd, a
  closed fd, a directory and a write-only fd; a fd closed and opened again; leaks.
- **Bonus:** the same behaviour with `-D BONUS_MODE=1`, `make bonus`, exactly one static variable, 3 to 10 fds read in turn, in reverse, at random and
  in bursts, a fd that reaches EOF before the others (and keeps returning `NULL`), the same file on two fds, the standard input among the fds, a fd
  reopened while another one is alive, leaks.
- **Binary data** is undefined in the subject. Here a line is cut at `\n` and returned as a C string: a NUL byte ends the string for the caller, but
  the bytes after it are not lost, so the next call returns the next line. The checks only fix that: nothing crashes, nothing is lost or repeated.
- **Leaks** (the caller frees every line): a file read to the end leaves nothing in use (valgrind: not a byte, even reachable). A caller that stops
  early cannot free the stash, which has no API: it stays reachable through the static variable, and the check is that nothing is lost.
  valgrind runs on Linux (the Docker image); on macOS the `leaks --atExit` tool is used, with fewer cases because it takes about 6 seconds a run; if
  neither runs, the leak checks are skipped (SKIP).
- **Skipped on purpose:** the subject wants the files at the root of the repository and `get_next_line_bonus.h` and `get_next_line_utils_bonus.c`; this
  project keeps its files in `sources/` and `include/`, with one set of sources for both builds, so those two checks are SKIP, not PASS.

## Algorithm

`read()` returns blocks of `BUFFER_SIZE` bytes that do not line up with lines. One block can hold several lines, or only part of one. What was read past the end of the returned line must therefore survive until the next call. It is kept in a **static "stash"**: a single `t_stash` in the mandatory part, and in the bonus a linked list of `t_stash` nodes, one per fd that has bytes stored, reached from one static pointer. The list has no fixed size, so any fd the system hands out works (a fixed array would have to guess the fd limit, which Linux sets at run time). A node is added on the first call for its fd and removed as soon as its buffer is freed, so finished fds cost nothing. A stash is a growable buffer: `data` is the allocation, `cap` its size, and the bytes not returned yet are the `len` bytes starting at `data + start`.

The code is laid out like this: one header, and the same sources for both libraries.

```
include/get_next_line.h                  every prototype, grouped by file
include/core/get_next_line_libs.h        system headers
include/core/get_next_line_defines.h     BONUS_MODE (0 by default) and BUFFER_SIZE
include/core/get_next_line_structs.h     t_stash
sources/get_next_line.c                  get_next_line() alone
sources/get_next_line_utils.c            gnl_stash_clear, gnl_extract_line, gnl_read_until_newline
                                         (+ static gnl_stash_move, gnl_stash_reserve)
sources/get_next_line_bonus.c            only with BONUS_MODE: gnl_bonus_get_next_line
                                         (+ static gnl_get_stash, gnl_remove_stash)
```

`make bonus` compiles the same files with `-D BONUS_MODE=1` (objects in `build/bonus/`). After checking `fd` and `BUFFER_SIZE`, `get_next_line()` then hands over to `gnl_bonus_get_next_line()` under `if (BONUS_MODE)`. That function is declared in both builds and defined only in the bonus one; in the mandatory build the branch is dead, and the compiler drops the call. Both builds have a single static variable, the `t_stash` of `get_next_line()`: in the bonus, its `next` field is the head of the list of stashes, one per fd. `gnl_get_stash` finds or adds the node of an fd, `gnl_remove_stash` unlinks and frees it.

Each call to `get_next_line(fd)`:

1. **Validates** the input. A negative fd or a bad `BUFFER_SIZE` returns `NULL`. `read(fd, 0, 0)` then checks that the fd is readable. If not (for example, it was closed), the stash of that fd is freed, so a file reopened later on the same fd starts from a clean state. The mandatory stash records which fd its bytes came from: a bad call on another fd keeps them, and a call on another, valid fd drops them before reading, so lines from two fds are never mixed (reading several fds at once is what the bonus adds).
2. **Fills the stash** (`gnl_read_until_newline`). While the stash contains no `\n` and `read()` has not hit end of file, it makes room for one block (`gnl_stash_reserve`) and reads it directly after the stored bytes. Only the new bytes are searched for `\n`, because the older ones are already known to have none. It stops as soon as a newline arrives, so it reads as little as possible rather than the whole file.
   If the stash is still empty at end of file, there is nothing left: `get_next_line()` frees it and returns `NULL`.
3. **Extracts the line** (`gnl_extract_line`). It copies the stored bytes up to and including the first `\n`, or all of them at end of file, into a new string, then simply moves `start` past them. When the last stored byte is returned, the buffer is freed (and, in the bonus, the node of that fd).

**Why this design:**
- The static stash is the simplest structure that meets "read as little as possible" and keeps state between calls without a global variable.
- Returning a line only moves `start`, so the rest is never copied once per line.
- When there is no room after the stored bytes, `gnl_stash_reserve` moves them to the front of the same block if they fit there, and only otherwise to a new block twice as large as needed. Each byte is therefore copied only a constant number of times on average, and reading is linear in the file size even for a very long line with `BUFFER_SIZE=1`. A plain string joined with every block would copy the whole stash at each `read()`, which is quadratic.
- The buffer size is tied to the bytes still stored, not to the file size, so a long file does not make it grow. After a very long line the block can be much larger than what is left; once it is over four times larger than needed, the next refill moves the bytes to a block of the right size, so that memory is given back.

**Memory ownership:** the stash owns its buffer. A failed `read()` frees it and returns `NULL`. A failed `malloc` also returns `NULL` but keeps the stash: the fd has already moved past the stored bytes, so freeing them would lose data, and a later call returns the same line again. A caller that wants to tell a `malloc` failure from end of file can check `errno`, which `malloc` sets to `ENOMEM`. When the last stored byte is returned, the buffer is freed.

## Resources

- [`man 2 read`](https://man7.org/linux/man-pages/man2/read.2.html), [`man 3 malloc`](https://man7.org/linux/man-pages/man3/malloc.3.html), [`man 3 free`](https://man7.org/linux/man-pages/man3/free.3.html)
- [Static variables in C](https://en.cppreference.com/w/c/language/storage_duration)
- [File descriptors](https://en.wikipedia.org/wiki/File_descriptor)
- [Valgrind manual](https://valgrind.org/docs/manual/quick-start.html)

**Use of AI.** An AI assistant (Claude) reviewed the finished project against the subject, pointed out failures and explained why they did not match the subject, and proposed fixes.
