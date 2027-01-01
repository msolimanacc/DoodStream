from __future__ import annotations

import json
import subprocess
from pathlib import Path
from typing import Any

REPO_ROOT: Path = Path(__file__).resolve().parents[2]


def load_json(path: Path) -> Any:
    return json.loads(Path(path).read_text(encoding="utf-8"))


def load_yaml(path: Path) -> Any:
    proc = subprocess.run(
        [
            "ruby",
            "-ryaml",
            "-rjson",
            "-e",
            "puts JSON.generate(YAML.safe_load(File.read(ARGV[0]), aliases: true))",
            str(path),
        ],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        detail = proc.stderr.strip() or proc.stdout.strip() or f"exit code {proc.returncode}"
        raise RuntimeError(f"Failed to load YAML {path}: {detail}")
    return json.loads(proc.stdout)


def resolve_json_pointer(doc: Any, pointer: str) -> Any:
    if pointer in ("", "#"):
        return doc
    if pointer.startswith("#/"):
        raw_parts = pointer[2:].split("/")
    elif pointer.startswith("/"):
        raw_parts = pointer[1:].split("/")
    else:
        raise KeyError(f"Invalid JSON pointer: {pointer!r}")

    node: Any = doc
    for raw_part in raw_parts:
        part = raw_part.replace("~1", "/").replace("~0", "~")
        if isinstance(node, dict):
            node = node[part]
        elif isinstance(node, list):
            try:
                idx = int(part)
            except ValueError as exc:
                raise IndexError(f"Invalid array index {part!r} in pointer {pointer!r}") from exc
            if idx < 0:
                raise IndexError(f"Negative array index {part!r} in pointer {pointer!r}")
            node = node[idx]
        else:
            raise KeyError(f"Cannot resolve segment {part!r} on {type(node).__name__}")
    return node


def collect_refs(node: Any) -> list[str]:
    refs: list[str] = []

    def _walk(current: Any) -> None:
        if isinstance(current, dict):
            for key, value in current.items():
                if key == "$ref" and isinstance(value, str):
                    refs.append(value)
                else:
                    _walk(value)
        elif isinstance(current, list):
            for item in current:
                _walk(item)

    _walk(node)
    return refs
