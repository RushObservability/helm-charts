# Scheduling

[← Documentation](README.md)

In the core chart, `global.scheduling` applies to Query API, frontend, and the
anomaly engine. In `rush-observability-stack`, the same global block also
applies to SRE agent, OpenTelemetry Collector, and Vector.

Standalone StrideDB uses `stridedb.scheduling`. To inherit the global placement
rules, set `stridedb.inheritGlobalScheduling: true`.

```yaml
global:
  scheduling:
    nodeSelector:
      nodegroup: rush-apps
    tolerations:
      - key: rush-apps
        operator: Equal
        value: "true"
        effect: NoSchedule
```

Every Rush workload has a `scheduling` override. `nodeSelector` and `affinity`
maps merge with global maps. `tolerations` and `topologySpreadConstraints`
replace the global lists when set locally.

For example, this keeps the global affinity and tolerations but moves Query API
to a different node group:

```yaml
rush:
  queryApi:
    scheduling:
      nodeSelector:
        nodegroup: rush-api
```

Set `inheritGlobalScheduling: false` on a workload to ignore global scheduling.
In the stack, this is useful for `collectors.vector`, whose DaemonSet otherwise
runs only on nodes matching the global selector. Core component overrides live
under `rush` when using the stack.

See [the node-group example](../examples/rush-node-groups.yaml).
