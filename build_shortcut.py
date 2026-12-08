#!/usr/bin/env python3
"""Generate and sign a macOS Shortcut bound to the local run.sh path."""

import os
import plistlib
import shlex
import subprocess
import sys
import tempfile
import uuid


def main() -> int:
    base_dir = os.path.dirname(os.path.abspath(__file__))
    run_sh = os.path.join(base_dir, "run.sh")
    out_path = os.path.join(base_dir, "DeepSeek-SnapHUD.shortcut")

    shortcut = {
        "WFWorkflowClientVersion": "2612.0.4",
        "WFWorkflowMinimumClientVersion": 900,
        "WFWorkflowMinimumClientVersionString": "900",
        "WFWorkflowHasOutputFallback": False,
        "WFWorkflowHasShortcutInputVariables": False,
        "WFWorkflowIcon": {
            "WFWorkflowIconStartColor": 2071128575,
            "WFWorkflowIconGlyphNumber": 59771,
        },
        "WFWorkflowImportQuestions": [],
        "WFWorkflowInputContentItemClasses": [],
        "WFWorkflowOutputContentItemClasses": [],
        "WFWorkflowQuickActionSurfaces": [],
        "WFWorkflowTypes": ["MenuBar", "QuickActions"],
        "WFWorkflowActions": [
            {
                "WFWorkflowActionIdentifier": "is.workflow.actions.runshellscript",
                "WFWorkflowActionParameters": {
                    "UUID": str(uuid.uuid4()).upper(),
                    "Shell": "/bin/zsh",
                    "Script": shlex.quote(run_sh),
                    "InputMode": "to stdin",
                },
            }
        ],
    }

    with tempfile.NamedTemporaryFile(suffix=".shortcut", delete=False) as tf:
        unsigned_path = tf.name
        plistlib.dump(shortcut, tf, fmt=plistlib.FMT_BINARY)

    try:
        res = subprocess.run(
            [
                "/usr/bin/shortcuts",
                "sign",
                "--mode",
                "anyone",
                "--input",
                unsigned_path,
                "--output",
                out_path,
            ],
            capture_output=True,
            text=True,
        )
        if res.returncode != 0:
            sys.stderr.write(res.stderr or "shortcuts sign failed\n")
            return res.returncode
        os.chmod(out_path, 0o644)
        print(out_path)
        return 0
    finally:
        if os.path.exists(unsigned_path):
            os.remove(unsigned_path)


if __name__ == "__main__":
    raise SystemExit(main())
