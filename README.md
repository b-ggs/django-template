# django-template

A template project with:

- Python 3.14
- Node.js 24 LTS
- Django 5.2 LTS
- Postgres 17
- Tailwind v4

## Features

- Development inside Docker
- Django settings such as `SECRET_KEY` and `ALLOWED_HOSTS` are configured with environment variables out of the box
- Can be easily deployed to [Heroku][heroku] or [Dokku][dokku]
- Static files are served with [Whitenoise][whitenoise]
- Errors can be sent to [Sentry][sentry] or [GlitchTip][glitchtip]

[heroku]: https://heroku.com
[dokku]: https://dokku.com/
[whitenoise]: http://whitenoise.evans.io/en/stable/
[sentry]: https://sentry.io/
[glitchtip]: https://glitchtip.com/

<!-- BEGIN: remove-after-make-rename -->

## Making it your own

Click on the **"Use this template"** button on GitHub and create a new repository.

Clone your new repository.

Ensure that you have GNU or BSD Make installed.

Run the `rename` Makefile target to replace all instances of `django_template` and `django-template` with your project's name in snake_case and kebab-case, respectively.

```bash
make rename PROJECT_NAME=my_project_name_with_underscores
```

<!-- END: remove-after-make-rename -->

## Running the project locally

Ensure that you have the following installed:

- GNU or BSD Make
- Docker
- Docker Compose

Build your development environment.

```bash
make build
```

Run your development environment.

```bash
make start
```

Open an interactive shell into the Docker container that contains the Django project.

```bash
make sh
```

Several bash aliases exist in the Django Docker container such as:

- `dj`: `python3 manage.py`
- `djrun`: `python3 manage.py runserver_plus 0:8000 --nopin --nostatic`
- `djtest`: `python3 manage.py test --settings=django_template.settings.test -v=2`
- `djtestkeepdb`: `python3 manage.py test --settings=django_template.settings.test -v=2 --keepdb`
- `celeryworker`: `celery -A django_template worker --loglevel=info`
- `celerybeat`: `celery -A django_template beat --loglevel=info`
- `celerydev`: `celery -A django_template worker -B --loglevel=info` (worker with embedded Beat)
- `tailwindbuild`: `npm run tailwind:build`
- `tailwindwatch`: `npm run tailwind:watch`

Open additional shells with `make sh` to run the development server, Celery processes, and Tailwind watcher concurrently in the same Django container.

Run all outstanding migrations.

```bash
# Inside the Django Docker container
dj migrate
```

Spin up the development server.

```bash
# Inside the Django Docker container
djrun
```

The Django app will be available at http://localhost:8000/.

Check out the [Makefile](Makefile) for other useful commands.

## Deploying to a managed or self-hosted service

- [Deploying to Dokku](docs/deploying_to_dokku.md)
