# neev-dagger

A [Woodpecker CI](https://woodpecker-ci.org) plugin that runs one [Dagger](https://dagger.io) function as a pipeline step. Every detail of the call is written in the workflow file.

> **Status:** early. A first version, a Bash script (`neev-dagger`), works and is tested on Woodpecker's local backend. The container image for the Docker backend is not built yet. Settings may change.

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
        cache-key:                        # Dagger argument
          from_secret: cache_key          # Woodpecker secret
      engine:
        from_secret: dagger_engine_host
      export: out/
```

Secrets go under `settings:`, not `environment:`. In Woodpecker 3, a step with both `settings:` and `environment:` is not run as a plugin.

The plugin turns this into:

```sh
dagger --progress plain -vv -m .dagger/modules/ci call \
  lint-results --branch "$BRANCH" --base "$BASE" \
  --cache-key env://NEEV_DAGGER_SECRET_1 \
  export --path out/
```

Each secret is put in its own environment variable and passed as `env://NAME`, so its value never shows up on a command line or in a log.

## Settings

| Setting | Required | Meaning |
| --- | --- | --- |
| `module` | no (default: the repo's `dagger.json`) | Path or Git URL of the Dagger module |
| `function` | yes | Function to call, named as `dagger call` names it. Can be a chain (`lint-results export`) |
| `args` | no | Map of the function's arguments. Values can use Woodpecker's variables |
| `module_args` | no | Arguments for the module's constructor |
| `secrets` | no | Map of the function's secret arguments to values, normally `from_secret:`. Passed as `env://NAME` |
| `module_secrets` | no | The same, for the module's constructor |
| `engine` | no | Address of a remote Dagger engine (`_EXPERIMENTAL_DAGGER_RUNNER_HOST`) |
| `engine_connect_timeout` | no (default 30) | Seconds to wait for a `tcp://` engine before failing |
| `export` | no | Path to write a returned folder or file to |
| `exit_code_file` | no | A file in the export that holds the step's exit status, for functions that report a status instead of failing |
| `verbosity` | no (default `-vv`) | Dagger's log level |
| `retry_lost_session` | no (default off) | Planned, not built yet: run the call once more if the engine drops the session |

## Backends

The plugin will ship two ways, built from one source:

- **Local backend:** the executable `neev-dagger` on the agent's `$PATH`, with `jq` and `dagger` beside it. Write `image: neev-dagger` (a bare name or an absolute path; the local backend does not accept a registry name such as `ghcr.io/...`).
- **Docker and Kubernetes backends:** a container image (not built yet).

## Behavior

- A failing function fails the step with the function's exit status, and the whole output goes to the step log.
- Secret values never appear in the log or on the command line.
- If `engine` is set, the call goes only to that engine. If a `tcp://` engine can't be reached, the step fails quickly and names the engine.
- Cancelling the step stops the `dagger` process.
- The plugin has no time limit of its own. Woodpecker's timeout applies.

## Tests

| Script | What it runs | Needs |
| --- | --- | --- |
| `tests/unit.sh` | The plugin against a fake `dagger` (`tests/stub/dagger`): arguments, secrets, failures, export, exit codes, engine checks, cancel | bash, jq |
| `tests/engine.sh` | The plugin against a real Dagger engine, calling the test module in `tests/module` | plus dagger and Docker |
| `tests/woodpecker.sh` | The plugin as a Woodpecker step, with `woodpecker-cli exec` on the local backend (`tests/woodpecker/*.yml`) | plus woodpecker-cli |

GitHub Actions runs all three on every push and pull request (`.github/workflows/test.yml`), with Dagger and Woodpecker pinned there.

## Contributing

The project is at an early stage. Issues and discussion are welcome.
