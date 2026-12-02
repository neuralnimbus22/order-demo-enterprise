# RabbitMQ notify

Posts one message per Testkube run to a RabbitMQ queue: the workflow, the execution,
the status, a link to the run, and the failed checks when a results file is given.

The Test Workflow template `rabbitmq-notify` ([`testkube/stack-checker/rabbitmq-notify.yaml`](../../testkube/stack-checker/rabbitmq-notify.yaml))
runs [`notify.py`](notify.py). Add it as the last step of any workflow:

```yaml
- name: Post the result to RabbitMQ
  condition: always
  template:
    name: rabbitmq-notify
    config:
      queue: my-queue
```

The broker login comes from the `rabbitmq-credentials` Secret in the runner's namespace (key `url`).
The script never prints that URL, because it holds the password.
