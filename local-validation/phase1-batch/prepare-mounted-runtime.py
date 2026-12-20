#!/usr/bin/env python3
"""Add role-specific, read-only payload mounts to a disposable Harbor task."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess


def mount(source: Path, target: str) -> dict:
    source = source.resolve()
    if not source.exists():
        raise SystemExit(f"mount source does not exist: {source}")
    return {
        "type": "bind",
        "source": str(source),
        "target": target,
        "read_only": True,
    }


def write_compose(path: Path, mounts: list[dict]) -> None:
    document = {}
    if path.exists():
        text = path.read_text()
        # The only reduced-40 verifier overlay is ID72's network isolation.
        # Agent overlays are replaced below, so no YAML dependency is needed.
        if path.parent.name == "tests" and "network_mode: none" in text:
            document = {"services": {"main": {"network_mode": "none"}}}
        else:
            raise SystemExit(f"unsupported existing Compose overlay: {path}")
    services = document.setdefault("services", {})
    main = services.setdefault("main", {})
    targets = {item["target"] for item in mounts}
    existing = []
    for item in main.get("volumes", []):
        if isinstance(item, dict) and item.get("target") in targets:
            continue
        if isinstance(item, str) and item.split(":", 2)[1:2] and item.split(":")[1] in targets:
            continue
        existing.append(item)
    main["volumes"] = [*existing, *mounts]
    # JSON is valid YAML and avoids depending on a particular YAML emitter.
    path.write_text(json.dumps(document, indent=2) + "\n")


def make_agent_image_payload_free(path: Path) -> None:
    text = path.read_text()
    lines = text.splitlines()
    payload_lines = {
        "COPY data.sha256 /tmp/data.sha256",
        "COPY data/input /root/data",
        "RUN cd /root/data && sha256sum -c /tmp/data.sha256 && rm /tmp/data.sha256",
    }
    found = [line for line in lines if line in payload_lines]
    if found:
        if len(found) != 3:
            raise SystemExit(f"unrecognized Public A Dockerfile block in {path}")
        lines = [line for line in lines if line not in payload_lines]
    elif "COPY data/input" in text:
        raise SystemExit(f"unrecognized Public A Dockerfile block in {path}")
    lines = [
        "# Public A is mounted read-only and checked by the Harbor healthcheck."
        if line == "# Public production inputs, sha256-gated at build time."
        else line
        for line in lines
    ]
    lines.extend([
        "RUN mkdir -p /root/data /run/earthdatabench",
        "COPY data.sha256 /run/earthdatabench/public-data.sha256",
    ])
    path.write_text("\n".join(lines) + "\n")


def make_verifier_image_payload_free(path: Path) -> None:
    lines = path.read_text().splitlines()
    private_copies = [
        line for line in lines
        if line.startswith(("COPY reference ", "ADD reference "))
    ]
    if any(line != "COPY reference /tests/reference/" for line in private_copies):
        raise SystemExit(f"unrecognized private verifier COPY in {path}")
    lines = [line for line in lines if line not in private_copies]
    path.write_text("\n".join(lines) + "\n")


def verify_public_hashes(source: Path, manifest: Path) -> None:
    subprocess.run(
        ["sha256sum", "-c", str(manifest.resolve())],
        cwd=source,
        check=True,
    )


def add_agent_healthcheck(runtime: Path, manifest: Path, verify_hashes: bool) -> dict:
    task_path = runtime / "task.toml"
    text = task_path.read_text()
    if "[environment.healthcheck]" in text:
        raise SystemExit("mounted runtime does not support a pre-existing agent healthcheck")
    if verify_hashes:
        command = (
            "cd /root/data && sha256sum --quiet -c "
            "/run/earthdatabench/public-data.sha256"
        )
    else:
        expected_files = sum(
            bool(line.strip()) and not line.lstrip().startswith("#")
            for line in manifest.read_text().splitlines()
        )
        command = (
            f"test \"$(find /root/data -type f | wc -l)\" -eq {expected_files}"
        )
    with task_path.open("a") as handle:
        handle.write(
            "\n[environment.healthcheck]\n"
            f"command = {json.dumps(command)}\n"
            "interval_sec = 1\n"
            "timeout_sec = 1800\n"
            "retries = 1\n"
        )
    return {"command": command, "verifies_mounted_sha256": verify_hashes}


def locked_runtime_mounts(private_case: Path | None, reference: Path) -> list[dict]:
    """Mount a declared frozen verifier runtime without case-specific logic."""
    lock_path = reference / "environment_lock.json"
    if not lock_path.is_file():
        return []
    lock = json.loads(lock_path.read_text())
    python = lock.get("python")
    if not isinstance(python, dict) or "executable" not in python:
        return []
    executable = Path(python["executable"])
    if executable.name != "python" or executable.parent.name != "bin":
        raise SystemExit(f"unsupported locked Python executable: {executable}")
    target_root = executable.parent.parent

    packaged_root = private_case / "runtime/root" if private_case else None
    if packaged_root and packaged_root.is_dir():
        source_root = packaged_root
        os_release = private_case / "runtime/os-release"
    else:
        configured = os.environ.get("EDB_VERIFIER_RUNTIME_ROOT")
        if not configured:
            raise SystemExit(
                "this verifier declares a locked runtime; provide "
                "priv/<domain>/<case>/runtime/root or EDB_VERIFIER_RUNTIME_ROOT"
            )
        source_root = Path(configured)
        os_release = Path(os.environ.get("EDB_VERIFIER_OS_RELEASE", "/etc/os-release"))
    if not (source_root / "bin/python").is_file():
        raise SystemExit(f"locked verifier runtime has no bin/python: {source_root}")
    if not os_release.is_file():
        raise SystemExit(f"locked verifier os-release is missing: {os_release}")
    with os_release.open("rb") as handle:
        actual_os_sha256 = hashlib.file_digest(handle, "sha256").hexdigest()
    if actual_os_sha256 != lock.get("os_release_sha256"):
        raise SystemExit("locked verifier os-release SHA-256 mismatch")
    return [
        mount(source_root, str(target_root)),
        mount(os_release, "/etc/os-release"),
    ]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source_task", type=Path)
    parser.add_argument("runtime_task", type=Path)
    parser.add_argument("--verify-public-hashes", action="store_true")
    args = parser.parse_args()

    source = args.source_task.resolve()
    runtime = args.runtime_task.resolve()
    slug = os.environ.get("EDB_SLUG", source.name)
    domain = os.environ.get("EDB_DOMAIN", source.parent.name)
    for relative in (
        "environment/data",
        "tests/reference",
        "tests/input",
        "tests/expert_product",
    ):
        shutil.rmtree(runtime / relative, ignore_errors=True)

    public_source = source / "environment/data/input"
    public_root = os.environ.get("EDB_PUBLIC_ROOT")
    public_manifest = source / "environment/data.sha256"
    if public_root:
        public_case = Path(public_root).resolve() / "pub" / domain / slug
        public_source = public_case / "data"
        public_manifest = public_case / "data.sha256"
        expected_manifest = source / "environment/data.sha256"
        if not public_manifest.is_file() or not expected_manifest.is_file():
            raise SystemExit(f"Public A hash manifest is missing for {domain}/{slug}")
        if public_manifest.read_bytes() != expected_manifest.read_bytes():
            raise SystemExit(f"Public A hash manifest differs from Git for {domain}/{slug}")
    if not public_source.is_dir():
        raise SystemExit(f"Public A directory is missing: {public_source}")
    if args.verify_public_hashes:
        verify_public_hashes(public_source, public_manifest)

    make_agent_image_payload_free(runtime / "environment/Dockerfile")
    make_verifier_image_payload_free(runtime / "tests/Dockerfile")
    healthcheck = add_agent_healthcheck(
        runtime, public_manifest, verify_hashes=args.verify_public_hashes
    )
    agent_mounts = [mount(public_source, "/root/data")]
    if any(item["target"] != "/root/data" for item in agent_mounts):
        raise SystemExit("private or unexpected payload mounted into the agent")
    agent_compose = runtime / "environment/docker-compose.yaml"
    if agent_compose.exists():
        if "/root/data" not in agent_compose.read_text():
            raise SystemExit(f"unsupported existing agent Compose overlay: {agent_compose}")
        agent_compose.unlink()
    write_compose(runtime / "environment/docker-compose.yaml", agent_mounts)

    private_case = None
    private_root = os.environ.get("EDB_PRIVATE_ROOT")
    if private_root:
        private_case = Path(private_root).resolve() / "priv" / domain / slug
    reference_source = private_case / "reference" if private_case else source / "tests/reference"
    if not reference_source.is_dir():
        raise SystemExit(f"private verifier reference directory is missing: {reference_source}")
    verifier_mounts = [mount(reference_source, "/tests/reference")]
    for directory in ("input", "expert_product"):
        candidate = (
            private_case / ("scoring_input" if directory == "input" else directory)
            if private_case else source / "tests" / directory
        )
        if candidate.is_dir():
            verifier_mounts.append(mount(candidate, f"/tests/{directory}"))

    verifier_mounts.extend(locked_runtime_mounts(private_case, reference_source))

    write_compose(runtime / "tests/docker-compose.yaml", verifier_mounts)
    replay = runtime / "solution/author-replay.tar"
    if not replay.exists() and private_case:
        private_replay = private_case / "solution/author-replay.tar"
        if private_replay.is_file() and (runtime / "solution/solve.sh").is_file():
            replay.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(private_replay, replay)
    if replay.exists():
        expected = json.loads((runtime / "solution/replay.json").read_text())["archive_sha256"]
        with replay.open("rb") as handle:
            actual = hashlib.file_digest(handle, "sha256").hexdigest()
        if actual != expected:
            raise SystemExit(f"author replay SHA-256 mismatch for {slug}")

    report = {
        "schema_version": "earthdatabench-mounted-runtime.v1",
        "slug": slug,
        "payload_mode": "mount",
        "public_hashes_verified": args.verify_public_hashes,
        "agent_healthcheck": healthcheck,
        "agent_mounts": agent_mounts,
        "verifier_mounts": verifier_mounts,
        "private_payload_in_agent_mounts": any(
            item["target"].startswith("/tests") for item in agent_mounts
        ),
    }
    (runtime / "mount-manifest.json").write_text(json.dumps(report, indent=2) + "\n")
    print(f"MOUNTED_RUNTIME {slug} agent=1 verifier={len(verifier_mounts)} path={runtime}")


if __name__ == "__main__":
    main()
