# isaacsim-starter

Template for running Isaac Sim scripts. Everything this machine needs lives in this
directory: no global uv or git config, nothing changed outside it.

## Install

```bash
./run --sync      # 172 packages, .venv ~23 GB
```

## Run

```bash
./run python scripts/app.py --headless --steps 30   # empty stage, 30 frames
./run --empty                                       # editor, empty scene
./run --help
```

`scripts/app.py` pins the required order: create `SimulationApp` first, import Kit and
USD modules after it.

`./scripts/check.sh` asserts the environment still is what it should be.
