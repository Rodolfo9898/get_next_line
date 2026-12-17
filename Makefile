# **************************************************************************** #
#                                                                              #
#                                                         :::      ::::::::    #
#    Makefile                                           :+:      :+:    :+:    #
#                                                     +:+ +:+         +:+      #
#    By: rperez-t <rperez-t@student.42belgium.be>   +#+  +:+       +#+         #
#                                                 +#+#+#+#+#+   +#+            #
#    Created: 2026/11/03 14:34:52 by rperez-t          #+#    #+#              #
#    Updated: 2026/12/09 23:00:00 by rperez-t         ###   ########.fr        #
#                                                                              #
# **************************************************************************** #

include mk/colors.mk
include mk/hint.mk
include mk/config.mk
include mk/sources.mk

all: $(NAME)

$(NAME): $(OBJS)
	@$(call run,$(AR) $(NAME) $(OBJS))

bonus: $(BONUS_NAME)

$(BONUS_NAME): $(BONUS_OBJS)
	@$(call run,$(AR) $(BONUS_NAME) $(BONUS_OBJS))

# The headers each object uses come from its .d file (DEPFLAGS).
$(OBJS) $(BONUS_OBJS): $(STAMP)

$(STAMP):
	@$(RM) .buffer_size_*
	@touch $@

$(OBJ_DIR)/%.o: $(SRC_DIR)/%.c
	@mkdir -p $(@D)
	@$(call run,$(CC) $(CFLAGS) $(DEPFLAGS) -c $< -o $@)

$(OBJ_BONUS_DIR)/%.o: $(SRC_DIR)/%.c
	@mkdir -p $(@D)
	@$(call run,$(CC) $(CFLAGS) $(BONUS_FLAGS) $(DEPFLAGS) -c $< -o $@)

clean:
	@$(call remove,$(BUILD_DIR),Removing the objects of get_next_line,objects of get_next_line)

fclean: clean
	@$(call remove,$(NAME),Removing the library $(NAME))
	@$(call remove,$(BONUS_NAME),Removing the library $(BONUS_NAME))
	@$(call remove,.buffer_size_*,Removing the stamp of the last BUFFER_SIZE,stamp of the last BUFFER_SIZE)

re: fclean all

# The checks of tests/ on this machine, each on its build: make test-mandatory,
# make test-bonus, or make test for both (it fails when one check fails). make
# docker-mandatory and make docker-bonus run the same checks in the Docker
# image, which has every tool they use.
test: all bonus
	@bash tests/mandatory.sh; m=$$?; bash tests/bonus.sh; s=$$((m + $$?)); exit $$((s > 255 ? 255 : s))

test-mandatory: all
	bash tests/mandatory.sh

test-bonus: bonus
	bash tests/bonus.sh

# Every rule rebuilds the image, so it always tests the current sources
# (docker's cache makes this instant when nothing changed).
docker-build:
	docker build -t $(DOCKER_IMAGE) .

# An interactive shell exits with the status of its last command, which says
# nothing about the rule: only 125, docker itself failing, is an error.
docker-shell: docker-build
	@docker run --rm -it $(DOCKER_IMAGE) bash || [ $$? -ne 125 ]

# tests/mandatory.sh and tests/bonus.sh run in the image, with valgrind: the exit status is
# the number of failed checks.
docker-mandatory: docker-build
	docker run --rm -e FORCE_COLOR $(DOCKER_IMAGE) bash tests/mandatory.sh

docker-bonus: docker-build
	docker run --rm -e FORCE_COLOR $(DOCKER_IMAGE) bash tests/bonus.sh

# Removes the test image once you are done with it.
docker-clean:
	@if docker image inspect $(DOCKER_IMAGE) >/dev/null 2>&1; then \
		$(call explain,Removing the docker image $(DOCKER_IMAGE)); \
		$(call run,docker rmi $(DOCKER_IMAGE)); \
	else \
		$(call warn,nothing to remove: there is no docker image $(DOCKER_IMAGE)); \
	fi

.PHONY: all bonus clean fclean re test test-mandatory test-bonus \
	docker-build docker-shell docker-mandatory docker-bonus docker-clean

-include $(DEP_FILES)
