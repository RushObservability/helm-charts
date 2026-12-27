# Example values files

Pick the one that matches what you are doing, then set only what it asks for.
None of these are meant to be copied wholesale — they show the handful of
values each scenario needs, out of the ~613 the chart defines.

## Start here

| You want to | Use | Chart |
|---|---|---|
| Try Rush on a laptop or dev cluster | [rush-single.yaml](rush-single.yaml) | `rush-observability` |
| Install the full stack with collectors | [rush-stack.yaml](rush-stack.yaml) | `rush-observability-stack` |
| Run production with high availability | [rush-ha.yaml](rush-ha.yaml) | `rush-observability` |

## Configure storage

[Build the StrideDB and API images and create the credentials Secret](../docs/stridedb.md)
before installing. The single-node and stack examples include the database.
The high-availability example uses external HTTPS storage. The stack nests
core values under `rush`. See [S3 tiering](rush-s3-tiering.yaml) for optional offload.

## Tuning a running install

| Goal | Example | Guide |
|---|---|---|
| Keep signals for longer or shorter | [rush-retention.yaml](rush-retention.yaml) | [Operations](../docs/operations.md) |
| Pin workloads to dedicated nodes | [rush-node-groups.yaml](rush-node-groups.yaml) | [Scheduling](../docs/scheduling.md) |

## Applying one

```bash
helm upgrade --install rush \
  charts/rush-observability \
  --namespace observability --create-namespace \
  -f examples/rush-single.yaml
```

Values files compose, so a scenario file and a tuning file can be combined:

```bash
  -f examples/rush-ha.yaml -f examples/rush-retention.yaml
```

Later files win, so put the more specific one last.

## Where else to look

- [Chart README](../charts/rush-observability/README.md) — every value, with type and default
- [docs/](../docs/) — task-based guides
- [values.yaml](../charts/rush-observability/values.yaml) — defaults, grouped by how often you change them
