# coding-agents

Keep one list of coding models in step across two files with
[batfiles](https://github.com/abatkin/batfiles), without touching the settings
the agent keeps for itself.

| File | Managed by batfiles |
| --- | --- |
| `models.conf` | The whole file, generated from [`agent/models.conf.tmpl`](agent/models.conf.tmpl) |
| `settings.json` | Only `provider.availableModels`; the last model used, trusted directories, and the rest stay yours |

The model IDs are written once, in [`batfiles.toml`](batfiles.toml). Read that
next: it is commented, and it is what runs. The agent and its models are made
up, so nothing here changes a real program's configuration.

## Before you start

- [batfiles](https://github.com/abatkin/batfiles#installing) on your `PATH`.
- Git, and `diff` for one of the steps. The commands below are for a POSIX shell
  on Linux or macOS. The manifest itself also works on Windows.

## Try it in a temporary directory

`BATFILES_HOME` moves only the destinations. Set the other three as well, so the
trial does not use your real variables, cache, or action history:

```sh
git clone https://github.com/batfiles-samples/coding-agents.git
cd coding-agents
demo="$(mktemp -d)"
export BATFILES_DIR="$PWD" BATFILES_HOME="$demo/home"
export BATFILES_CONFIG_DIR="$demo/config" BATFILES_CACHE_DIR="$demo/cache"
export BATFILES_STATE_DIR="$demo/state"
```

Start with settings the agent has already written:

```sh
agent="$BATFILES_HOME/.config/coding-agents-demo"
mkdir -p "$agent"
cp examples/settings.json "$agent/settings.json"
```

The manifest picks a list by processor. Pick one yourself, so that your results
match these, then preview:

```sh
batfiles vars set MODEL_PROFILE best
batfiles sync --dry-run -v
```

After the directories in use, the preview says what each action would do. It
names the setting it would assign, but never shows a value or the generated
text. Paths are shortened here:

```text
template agent-models
would render .../models.conf from .../agent/models.conf.tmpl
edit-config agent-settings
would back up .../settings.json to .../settings.json.batfiles-backup-20261225T182354Z
would edit .../settings.json
would assign ["provider", "availableModels"]
run agent-reload
would run agent-reload: echo The model list changed. Restart the agent.
```

Apply it, and compare the settings with their backup:

```sh
batfiles sync
cat "$agent/models.conf"
diff "$agent"/settings.json.batfiles-backup-* "$agent/settings.json"
```

One line of the settings changed:

```diff
<     "availableModels": ["model-a"]
---
>     "availableModels": ["model-a", "model-b", "model-c"]
```

Sync again. It prints nothing, writes neither file, makes no backup, and does
not run the reload command. With `-v` it says why:

```sh
batfiles sync
batfiles sync -v
```

```text
template agent-models
unchanged .../models.conf
edit-config agent-settings
unchanged .../settings.json
run agent-reload
not run: nothing it follows changed
```

## Change the list

Change a setting batfiles does not manage, as the agent would, and then choose
the other profile for one run:

```sh
sed -i.orig 's/"lastUsedModel": "model-b"/"lastUsedModel": "model-c"/' "$agent/settings.json"
batfiles sync --var MODEL_PROFILE=worst
cat "$agent/models.conf" "$agent/settings.json"
```

Both files now offer only `model-d`, and the reload command ran.
`lastUsedModel` is still `model-c`, although that is no longer on the list:
batfiles leaves it for the agent to sort out.

There are three ways to choose a profile. Each overrides the ones before it:

| Choice | Lasts |
| --- | --- |
| `batfiles vars set MODEL_PROFILE worst` | On this machine, until you change it |
| `BATFILES_VAR_MODEL_PROFILE=worst batfiles sync` | One run, or as long as the variable is exported |
| `batfiles sync --var MODEL_PROFILE=worst` | One run |

`batfiles vars unset MODEL_PROFILE` clears the first and returns to the
manifest's own choice. `batfiles vars list` shows the value in force and where it
came from.

## Give one machine its own list

Data in the manifest can be replaced on one machine by a `data.toml` beside its
`vars.toml`:

```sh
cp examples/data.toml "$BATFILES_CONFIG_DIR/data.toml"
batfiles sync
cat "$agent/models.conf"
```

`models.best = ["model-a"]` replaces the **whole** `models` table, not just its
`best` entry, so this machine offers `model-a` and has no `worst`. Choosing it
fails before anything is written:

```sh
batfiles sync --var MODEL_PROFILE=worst
```

```text
error: .../agent/models.conf.tmpl cannot be rendered at line 4, column 20: a dictionary has no entry for the key looked up in it
```

To recover, choose a profile that exists, add `models.worst` to `data.toml`, or
delete `data.toml` to return to the manifest's lists. The saved profile is still
`best`, so an ordinary sync works again:

```sh
batfiles sync
```

This is different from how `settings.json` is edited. There, only the value at
the assigned path is replaced, and what is beside it is kept.

## Include it from another repository

[`examples/leaf/batfiles.toml`](examples/leaf/batfiles.toml) is a repository that
includes this one three times, each with its own directory. Use a copy, since
the sync clones this repository into it:

```sh
cp -r examples/leaf "$demo/leaf"
export BATFILES_DIR="$demo/leaf"
batfiles sync --dry-run
batfiles sync
grep . "$agent"/*/models.conf
```

The preview warns that the remote is not materialized. A dry run fetches
nothing, so until the first sync it cannot list what the inclusions would do.

With `examples/data.toml` still in place, the three offer:

| Inclusion | Data it is given | `best` |
| --- | --- | --- |
| `defaults` | None, so it uses this repository's own | `model-a`, `model-b`, `model-c` |
| `literal` | `data`, written in the including manifest | `model-x` |
| `passed` | `pass-data = ["models"]`: the including repository's value, as this machine's `data.toml` replaces it | `model-a` |

`data.toml` belongs to the including repository, so it reaches only `passed`.
Without it, `passed` would offer `team-model-large`.

- Naming a key in `pass-data` that the including repository does not have is an
  error. So is naming one key in both `pass-data` and `data`.
- Variables are different: an inclusion can read **every** variable of the
  including repository. A variable built from private data, such as
  `"${data.private['path']}"`, hands that text to all of them, and an included
  repository can send what it reads to a server. Include only repositories you
  trust, and keep private values out of variables.

To include your own checkout instead of the published one, commit your changes
and set `BATFILES_VAR_SAMPLE_URL` to its path.

## Clean up

```sh
rm -rf "$demo"
unset demo agent BATFILES_DIR BATFILES_HOME BATFILES_CONFIG_DIR BATFILES_CACHE_DIR BATFILES_STATE_DIR
```

## Use it for a real agent

- Set `AGENT_DIR`, the destination names, and the assigned `path` to what your
  agent reads. Replace the template if it wants another format.
- Close the agent before you sync if it rewrites its settings while running.
- If its `.json` file has comments or trailing commas, add `format = "jsonc"` to
  the `edit-config` action.
- Add `mode = "0600"` to the template if the generated file is private. If the
  file already exists, run `chmod 600` on it first. Otherwise the sync that sets
  the mode leaves a backup with the old permissions.
  `edit-config` keeps the permissions a file has, so create a private settings
  file yourself first, containing `{}`.
- Backups are whole copies of a file, secrets included, and batfiles never
  deletes them.
- Removing an action leaves what it wrote.

## Reference

[`template`](https://github.com/abatkin/batfiles/blob/main/docs/actions/template.md) ·
[`edit-config`](https://github.com/abatkin/batfiles/blob/main/docs/actions/edit-config.md) ·
[triggers](https://github.com/abatkin/batfiles/blob/main/docs/triggers.md) ·
[data](https://github.com/abatkin/batfiles/blob/main/docs/variables.md#data) ·
[data for one inclusion](https://github.com/abatkin/batfiles/blob/main/docs/actions/include-remote.md#data-for-one-inclusion)
