.PHONY: build

build:
	docker compose build
	@echo ""
	@echo "You can now start your containers with \`make start\`"

start:
	docker compose up -d --remove-orphans
	@echo ""
	@echo "You can now enter your Django container with \`make sh\`"

stop:
	docker compose down --remove-orphans

restart: stop start

sh:
	@if [ -z "$$(docker compose ps -q web)" ]; then \
		echo "Your containers aren't running." >&2;  \
		echo "" >&2;  \
		echo "Run \`make start\` to start your containers." >&2;  \
		echo "" >&2;  \
		exit 1; \
	fi
	@echo ""
	@echo "You can run your development server with \`djrun\`"
	@echo ""
	@echo "Several bash aliases exist in this container such as:"
	@echo "  - \`dj\` - \`python3 manage.py\`"
	@echo "  - \`djtest\` - \`python3 manage.py test --settings=django_template.settings.test -v=2\`"
	@echo "  - \`djtestkeepdb\` - \`python3 manage.py test --settings=django_template.settings.test -v=2 --keepdb\`"
	@echo "  - \`celeryworker\` - start the Celery worker"
	@echo "  - \`celerybeat\` - start Celery Beat"
	@echo "  - \`celerydev\` - start the Celery worker with embedded Beat"
	@echo "  - \`tailwindbuild\` - build Tailwind CSS"
	@echo "  - \`tailwindwatch\` - watch and rebuild Tailwind CSS"
	@echo ""
	docker compose exec web bash

test:
	docker compose exec web python3 manage.py test --settings=django_template.settings.test -v=2

test-keepdb:
	docker compose exec web python3 manage.py test --settings=django_template.settings.test -v=2 --keepdb

# uv-bump raises pyproject's minimums after locking, so lock again to match.
# New hook versions can reformat files: the first pre-commit pass applies those
# fixes, and the second fails only if something still needs a hand fix.
bump-deps:
	docker compose run --rm --no-deps web bash -ceu '\
		uv-bump -v; \
		uv lock; \
		npx --yes npm-check-updates -u --target semver; \
		npm install; \
		pre-commit autoupdate; \
		pre-commit run --all-files || pre-commit run --all-files; \
		echo; echo "== Python upgrades held back by version caps =="; \
		uv tree --outdated --depth 1 | grep latest || echo "none"; \
		echo; echo "== npm upgrades held back by version caps =="; \
		npx --yes npm-check-updates --target latest'

# BEGIN: remove-after-make-rename
rename:
	@# Check if PROJECT_NAME is defined
	@if [ -z "$$PROJECT_NAME" ]; then \
		echo ""; \
		echo "Usage:"; \
		echo "    make rename PROJECT_NAME=my_project_name_with_underscores"; \
		echo ""; \
		exit 1; \
	fi

	@# Get a version of PROJECT_NAME but with dashes instead of underscores
	$(eval PROJECT_NAME_KEBAB := $(subst _,-,$(PROJECT_NAME)))

	@echo ""
	@echo "This Makefile target will:"
	@echo "1.) Replace all instances of the following in files and folders:"
	@echo "  - \`django_template\` with \`$(PROJECT_NAME)\`"
	@echo "  - \`django-template\` with \`$(PROJECT_NAME_KEBAB)\`"
	@echo ""
	@echo "Proceeding in 10 seconds..."
	@echo ""

	@sleep 10

	@# Rename the django_template directory
	mv django_template $(PROJECT_NAME)

	@# Replace all instances of django_template with PROJECT_NAME
	grep -rl django_template . | xargs perl -i -pe "s/django_template/$(PROJECT_NAME)/g"

	@# Replace all instances of django-template with PROJECT_NAME_KEBAB
	grep -rl django-template . | xargs perl -i -pe "s/django-template/$(PROJECT_NAME_KEBAB)/g"

	@# Remove template-only setup instructions and this target
	perl -0pi -e 's/^<!-- BEGIN: remove-after-make-rename -->\n.*?^<!-- END: remove-after-make-rename -->\n?//ms' README.md AGENTS.md
	perl -0pi -e 's/^# BEGIN: remove-after-make-rename\n.*?^# END: remove-after-make-rename\n?//ms' Makefile

	@# Reset git index
	rm .git/index
	git reset

	@echo ""
	@echo "Done!"
# END: remove-after-make-rename
