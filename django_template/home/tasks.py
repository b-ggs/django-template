import logging

from django_rq import job

logger = logging.getLogger(__name__)


@job
def hello_world():
    logger.info("Hello, world!")
