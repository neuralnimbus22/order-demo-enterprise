#!/usr/bin/env python3
"""Post one message per Testkube run to a RabbitMQ queue.

The rabbitmq-notify Test Workflow template runs this as the last step of a
workflow, so any workflow can report its result to a queue without its own code.

Environment:
    RABBITMQ_URL    amqp://user:password@host:5672/%2F, from the rabbitmq-credentials Secret
    QUEUE           queue name (default: test-results)
    RESULTS_FILE    optional JSON from the test step, with status and counts
    RUN_STATUS      passed or failed, set by Testkube
    WORKFLOW, EXECUTION_NAME, EXECUTION_ID, EXECUTION_URL   set by Testkube
"""
import datetime
import json
import os
import sys

import pika


def load_results(path):
    if not path or not os.path.exists(path):
        return None
    try:
        with open(path) as handle:
            return json.load(handle)
    except (OSError, ValueError):
        return None


def build_message():
    results = load_results(os.environ.get("RESULTS_FILE"))
    status = (results or {}).get("status") or os.environ.get("RUN_STATUS", "")
    message = {
        "workflow": os.environ.get("WORKFLOW"),
        "execution": os.environ.get("EXECUTION_NAME"),
        "execution_id": os.environ.get("EXECUTION_ID"),
        "status": status if status in ("passed", "failed") else "unknown",
        "sent_at": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "link": os.environ.get("EXECUTION_URL"),
    }
    if results:
        message["checks_passed"] = results.get("passed")
        message["checks_failed"] = results.get("failed")
        message["failed_checks"] = [c["name"] for c in results.get("checks", []) if not c.get("passed")]
    return message


def main():
    url = os.environ.get("RABBITMQ_URL")
    if not url:
        print("RABBITMQ_URL is not set. Create the rabbitmq-credentials Secret in the runner's namespace.")
        return 2
    queue = os.environ.get("QUEUE") or "test-results"
    message = build_message()

    params = pika.URLParameters(url)
    params.connection_attempts = 3
    params.retry_delay = 2
    try:
        connection = pika.BlockingConnection(params)
    except pika.exceptions.AMQPError as error:  # never print the URL: it holds the password
        print(f"Could not reach RabbitMQ on {params.host}:{params.port} ({type(error).__name__})")
        return 1
    channel = connection.channel()
    waiting = channel.queue_declare(queue=queue, durable=True).method.message_count
    channel.basic_publish(
        exchange="",
        routing_key=queue,
        body=json.dumps(message),
        properties=pika.BasicProperties(content_type="application/json", delivery_mode=2),
    )
    connection.close()

    print(f"Posted to RabbitMQ queue '{queue}' on {params.host}:{params.port}")
    print(f"Messages already waiting in the queue: {waiting}")
    print(json.dumps(message, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
