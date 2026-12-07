####################
# Base build stage #
####################

# Make sure Python version is in sync with CI configs
FROM ghcr.io/astral-sh/uv:python3.14-trixie-slim AS base

# Configure apt to keep downloaded packages for BuildKit caching
# https://docs.docker.com/reference/dockerfile/#example-cache-apt-packages
RUN rm -f /etc/apt/apt.conf.d/docker-clean \
  && echo 'Binary::apt::APT::Keep-Downloaded-Packages "true";' > /etc/apt/apt.conf.d/keep-cache

# Set up unprivileged user
RUN useradd --create-home django_template

# Set up project directory
ENV APP_DIR=/app
RUN mkdir -p "$APP_DIR" \
  && chown -R django_template:django_template "$APP_DIR"

# Set up node_modules so it's owned and writable by the unprivileged user
RUN mkdir -p "$APP_DIR/node_modules" \
  && chown -R django_template:django_template "$APP_DIR/node_modules"

# Set up virtualenv
ENV VIRTUAL_ENV=/venv
ENV UV_PROJECT_ENVIRONMENT=/venv
ENV PATH=/venv/bin:$PATH
RUN mkdir -p /venv \
  && chown -R django_template:django_template /venv

# Switch to unprivileged user
USER django_template

# Switch to project directory
WORKDIR $APP_DIR

# Set environment variables
# - PYTHONUNBUFFERED: Force Python stdout and stderr streams to be unbuffered
# - PORT: Set port that is used by Gunicorn. This should match the "EXPOSE"
#   command
ENV PYTHONUNBUFFERED=1
ENV PORT=8000

# Port used by this container to serve HTTP
EXPOSE 8000

# Set up entrypoint
COPY --chown=django_template:django_template entrypoint.sh ./
ENTRYPOINT ["./entrypoint.sh"]

# Serve project with gunicorn
CMD ["docker-start", "gunicorn"]

##############################
# Pre-production build stage #
##############################

FROM base AS pre-production

# Switch to root to install packages from apt
USER root

# Download NodeSource apt setup script
ADD https://deb.nodesource.com/setup_24.x /tmp/nodesource-setup.sh

# Install Node.js for Node dependencies
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
  --mount=type=cache,target=/var/lib/apt,sharing=locked \
  bash /tmp/nodesource-setup.sh \
  # The NodeSource setup script already runs apt-get update
  && apt-get install -y nodejs

# Switch back to unprivileged user
USER django_template

# Install main project dependencies
RUN --mount=type=bind,source=pyproject.toml,target=/app/pyproject.toml \
  --mount=type=bind,source=uv.lock,target=/app/uv.lock \
  --mount=type=cache,target=/home/django_template/.cache/uv,uid=1000 \
  uv sync --no-dev --frozen

# Install Node dependencies
RUN --mount=type=bind,source=package.json,target=/app/package.json \
  --mount=type=bind,source=package-lock.json,target=/app/package-lock.json \
  --mount=type=cache,target=/home/django_template/.npm,uid=1000 \
  npm ci

# Copy the project files
# Ensure that this is one of the last commands for better layer caching
COPY --chown=django_template:django_template . .

# Build minified Tailwind styles
RUN npm run tailwind:build

# Collect staticfiles
RUN SECRET_KEY=dummy python3 manage.py collectstatic --noinput --clear

##########################
# Production build stage #
##########################

FROM base AS production

# In CI, ensure that the GIT_REVISION build arg is set to the current git
# revision
ARG GIT_REVISION
ENV GIT_REVISION=$GIT_REVISION

# Temporarily switch to install packages from apt
USER root

# Install libpq-dev for psycopg
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
  --mount=type=cache,target=/var/lib/apt,sharing=locked \
  apt-get update \
  && apt-get install -y libpq-dev

# Switch back to unprivileged user
USER django_template

# Copy virtualenv from pre-production
COPY --from=pre-production --chown=django_template:django_template /venv /venv

# Copy staticfiles from pre-production
COPY --from=pre-production --chown=django_template:django_template /app/static_collected /app/static_collected

# Copy the project files
# Ensure that this is one of the last commands for better layer caching
COPY --chown=django_template:django_template . .

###################
# Dev build stage #
###################

FROM base AS dev

# Temporarily switch to install packages from apt
USER root

# Download Postgres PGP public key
ADD https://www.postgresql.org/media/keys/ACCC4CF8.asc /tmp/postgresql-pgp-public-key.asc

# Download NodeSource apt setup script
ADD https://deb.nodesource.com/setup_24.x /tmp/nodesource-setup.sh

# Install gnupg for installing Postgres client
# Install git for pre-commit
# Install Node.js for Node dependencies
# Install Postgres client for dslr import and export
# Install gettext for i18n
RUN --mount=type=cache,target=/var/cache/apt,sharing=locked \
  --mount=type=cache,target=/var/lib/apt,sharing=locked \
  apt-get update \
  && apt-get install -y gnupg \
  && sh -c 'echo "deb http://apt.postgresql.org/pub/repos/apt trixie-pgdg main" > /etc/apt/sources.list.d/pgdg.list' \
  && cat /tmp/postgresql-pgp-public-key.asc | gpg --dearmor | tee /etc/apt/trusted.gpg.d/apt.postgresql.org.gpg >/dev/null \
  && bash /tmp/nodesource-setup.sh \
  # The NodeSource setup script already runs apt-get update
  && apt-get install -y git nodejs postgresql-client-17 gettext

# Switch back to unprivileged user
USER django_template

# Install Node dependencies
RUN --mount=type=bind,source=package.json,target=/app/package.json \
  --mount=type=bind,source=package-lock.json,target=/app/package-lock.json \
  --mount=type=cache,target=/home/django_template/.npm,uid=1000 \
  npm ci

# Install all project dependencies
RUN --mount=type=bind,source=pyproject.toml,target=/app/pyproject.toml \
  --mount=type=bind,source=uv.lock,target=/app/uv.lock \
  --mount=type=cache,target=/home/django_template/.cache/uv,uid=1000 \
  uv sync --frozen

# Add shortcuts for interactive development shells
RUN echo "alias dj='python3 manage.py'" >> "$HOME/.bash_aliases" \
  && echo "alias djrun='python3 manage.py runserver_plus 0:8000 --nopin --nostatic'" >> "$HOME/.bash_aliases" \
  && echo "alias djtest='python3 manage.py test --settings=django_template.settings.test -v=2'" >> "$HOME/.bash_aliases" \
  && echo "alias djtestkeepdb='python3 manage.py test --settings=django_template.settings.test -v=2 --keepdb'" >> "$HOME/.bash_aliases" \
  && echo "alias celeryworker='celery -A django_template worker --loglevel=info'" >> "$HOME/.bash_aliases" \
  && echo "alias celerybeat='celery -A django_template beat --loglevel=info'" >> "$HOME/.bash_aliases" \
  && echo "alias celerydev='celery -A django_template worker -B --loglevel=info'" >> "$HOME/.bash_aliases" \
  && echo "alias tailwindbuild='npm run tailwind:build'" >> "$HOME/.bash_aliases" \
  && echo "alias tailwindwatch='npm run tailwind:watch'" >> "$HOME/.bash_aliases"

# Copy the project files
# Ensure that this is one of the last commands for better layer caching
COPY --chown=django_template:django_template . .
