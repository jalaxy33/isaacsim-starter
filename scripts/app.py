"""Open an empty stage, step the app, print a marker, exit.

Scripted counterpart to `./run --empty` (which opens the editor): this is the shape a
real tool starts from — SimulationApp, then Kit and USD on top of it.
"""

import argparse

from isaacsim import SimulationApp

parser = argparse.ArgumentParser()
parser.add_argument("--headless", action="store_true", help="run without a window")
parser.add_argument("--steps", type=int, default=60, help="app updates before exiting")
args = parser.parse_args()

app = SimulationApp({"headless": args.headless})

import omni.usd  # noqa: E402  (must come after SimulationApp)

stage = omni.usd.get_context().get_stage()
print(f"app: stage {stage.GetRootLayer().identifier}")

for _ in range(args.steps):
    app.update()

print("app: ok")
app.close()
