"""Run the shipped Xedats checks in a fresh, isolated Godot project."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


HERE = Path(__file__).resolve().parent
REPO = HERE.parent
CHECKS = (
    ("Import", "--editor", "--import"),
    ("2D", "res://addons/xedats/Tests_2D/xedats_2d_test.tscn"),
    ("Xebug provider", "res://addons/xedats/Tests_Xebug/xedats_xebug_provider_test.tscn"),
    ("glTF", "res://addons/xedats/Tests_GLTF/GLTF/xedats_gltf_fixture_runner.tscn"),
    ("Overlay doctor", "--script", "res://xedats_ext/doctor.gd"),
)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default="godot", help="Godot executable or path")
    args = parser.parse_args()
    godot = shutil.which(args.godot)
    if godot is None:
        parser.error(f"Godot executable not found: {args.godot}")

    project = Path(tempfile.mkdtemp(prefix="xedats-headless-"))
    print(f"Test project: {project}", flush=True)
    shutil.copyfile(HERE / "project.godot", project / "project.godot")
    shutil.copytree(REPO / "addons", project / "addons")
    shutil.copytree(
        REPO / "packages/XedatsProjectOverlay/xedats_ext", project / "xedats_ext"
    )

    state = project / "test-state"
    state.mkdir()
    (state / ".gdignore").touch()
    env = dict(
        os.environ, XDG_DATA_HOME=str(state), APPDATA=str(state), LOCALAPPDATA=str(state)
    )
    failed = []
    for label, *options in CHECKS:
        print(f"\n=== {label} ===", flush=True)
        command = [godot, "--headless", "--path", str(project), *options]
        try:
            status = subprocess.run(command, env=env, timeout=180).returncode
        except subprocess.TimeoutExpired:
            print(f"{label} timed out after 180 seconds", flush=True)
            status = 1
        if status != 0:
            print(f"{label} failed (exit {status})", flush=True)
            failed.append(label)
            if label == "Import":
                break

    if failed:
        print(f"Failed: {', '.join(failed)}", flush=True)
        return 1
    print("All Xedats headless checks passed.", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
