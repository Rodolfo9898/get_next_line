# Linux test image for get_next_line: builds both libraries, get_next_line.a and
# get_next_line_bonus.a, from scratch, with the flags of mk/config.mk
# (-Wall -Wextra -Werror), and runs the checks under valgrind: tests/mandatory.sh,
# then tests/bonus.sh, both using tests/setup.sh. The exit status is the total number
# of failed checks. Its tests write into test_out/ of the image, never into your folder.
#
#   make docker-mandatory                                       # mandatory checks only
#   make docker-bonus                                           # bonus checks only
#   make docker-shell                                           # bash inside the image
#   make docker-build && docker run --rm get_next_line-test     # mandatory, then bonus
#   make docker-clean                                           # removes the image
FROM debian:trixie

RUN apt-get update \
	&& DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
		build-essential valgrind \
	&& rm -rf /var/lib/apt/lists/*

WORKDIR /work
COPY . .
RUN make && make bonus

CMD ["bash", "-c", "bash tests/mandatory.sh; m=$?; bash tests/bonus.sh; exit $((m + $?))"]
