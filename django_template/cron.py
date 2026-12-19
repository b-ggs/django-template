# RQ cron configuration, loaded by `python3 manage.py rqcron django_template.cron`
# https://python-rq.org/docs/cron/
# https://github.com/rq/django-rq#cron-jobs

from rq import cron

from django_template.home.tasks import hello_world

cron.register(
    hello_world,
    "default",
    interval=60 * 10,
    name="hello_world_every_10_minutes",
)
cron.register(
    hello_world,
    "default",
    cron="0 * * * *",
    name="hello_world_every_00",
)
