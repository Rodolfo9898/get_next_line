# Linux test image for get_next_line: builds both libraries, get_next_line.a and
# get_next_line_bonus.a, from scratch, with the flags of mk/config.mk
# (-Wall -Wextra -Werror), and has valgrind to test them with your own programs.
# There are no checks: the image proves that both libraries build on Linux. Its
# default command is make re, then make fclean bonus: the exit status says
# whether both compiled.
#
#   make docker-mandatory                                       # make re in the image
#   make docker-bonus                                           # make fclean bonus in the image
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

CMD ["bash", "-c", "make re && make fclean bonus"]
