# neev-dagger

A [Woodpecker CI](https://woodpecker-ci.org) plugin that runs one [Dagger](https://dagger.io) function as a pipeline step. Every detail of the call is written in the workflow file.

> **Status:** in design, not built yet. The settings and behavior below are the plan, and they may change.

## Why

When a CI step just runs a wrapper script, the YAML doesn't show what the step does. You can't see which function it calls, its inputs, which secrets reach it or which engine it runs on. You have to read the scripts to find out.

With this plugin, the workflow file says all of that, and Dagger runs the work:

- **Woodpecker** decides when a step runs, its time limit, its retries, its commit status and its log.
- **Dagger** builds containers and runs commands in them. Your functions stay in your Dagger module, so the same function also runs on a laptop, in GitHub Actions or in any other CI.
- **neev-dagger** connects a Woodpecker step to `dagger call`, and does nothing else.

It works with any project's Dagger module.

## Example

```yaml
steps:
  - name: lint
    image: neev-dagger
    settings:
      module: .dagger/modules/ci          # path or Git URL; default: the repo's dagger.json
      function: lint-results
      args:
        branch: ${CI_COMMIT_SOURCE_BRANCH}
        base: ${CI_COMMIT_PULL_REQUEST_BASE_SHA}
      secrets:
        cache-key: CACHE_KEY              # Dagger argument: environment variable
      engine:
        from_secret: dagger_engine_host
      export: out/
    environment:
      CACHE_KEY:
        from_secret: cache_key
```

The plugin turns this into:

```sh
dagger --progress plain -vv -m .dagger/modules/ci call \
  --cache-key env://CACHE_KEY \
  lint-results --branch "$BRANCH" --base "$BASE" \
  export --path out/
```

Secrets go to Dagger as `env://NAME`, so their values never show up on a command line or in a log.

## Settings

| Setting | Required | Meaning |
| --- | --- | --- |
| `module` | no (default: the repo's `dagger.json`) | Path or Git URL of the Dagger module |
| `function` | yes | Function to call, named as `dagger call` names it. Can be a chain (`lint-results export`) |
| `args` | no | Map of the function's arguments. Values can use Woodpecker's variables |
| `module_args` | no | Arguments for the module's constructor |
| `secrets` | no | Map of Dagger argument to environment variable, passed as `env://NAME` |
| `engine` | no | Address of a remote Dagger engine |
| `export` | no | Path to write a returned folder or file to |
| `exit_code_file` | no | A file in the export that holds the step's exit status, for functions that report a status instead of failing |
| `verbosity` | no (default `-vv`) | Dagger's log level |
| `retry_lost_session` | no (default off) | Run the call once more if the engine drops the session |
| `dagger_version` | no | Version of the Dagger client. Must match the engine |

## Backends

The plugin will ship two ways, built from one source:

- **Local backend:** a single executable named `neev-dagger` on the agent's `$PATH`. On this backend, plugins are plain executables. The plugin must leave no files or processes behind, and it must stop `dagger` when the step is cancelled.
- **Docker and Kubernetes backends:** a container image.

## Planned behavior

- A failing function fails the step with Dagger's exit status, and the whole output goes to the step log.
- Secret values never appear in the log or in the process list.
- If `engine` is set, the call goes only to that engine. If the engine can't be reached, the step fails and says why.
- Cancelling the step stops the `dagger` process.
- The plugin has no time limit of its own. Woodpecker's timeout applies.

## Contributing

The project is at the design stage. Issues and discussion are welcome.
