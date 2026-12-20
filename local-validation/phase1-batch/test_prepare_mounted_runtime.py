#!/usr/bin/env python3

from __future__ import annotations

import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


MODULE_PATH = Path(__file__).with_name("prepare-mounted-runtime.py")
SPEC = importlib.util.spec_from_file_location("prepare_mounted_runtime", MODULE_PATH)
MODULE = importlib.util.module_from_spec(SPEC)
assert SPEC and SPEC.loader
SPEC.loader.exec_module(MODULE)


class MountedRuntimeTest(unittest.TestCase):
    def test_render_all_reduced_agent_dockerfiles_without_public_payload(self) -> None:
        repo = Path(__file__).resolve().parents[2]
        allowlist = repo / "reduced-40.txt"
        slugs = allowlist.read_text().splitlines()
        self.assertEqual(len(slugs), 40)
        for slug in slugs:
            with self.subTest(slug=slug), tempfile.TemporaryDirectory() as directory:
                source = next((repo / "tasks").glob(f"*/{slug}/environment/Dockerfile"))
                target = Path(directory) / "Dockerfile"
                target.write_text(source.read_text())
                MODULE.make_agent_image_payload_free(target)
                rendered = target.read_text()
                self.assertNotIn("COPY data/input", rendered)
                self.assertNotIn("COPY data.sha256 /tmp/data.sha256", rendered)
                self.assertNotIn("sha256sum -c /tmp/data.sha256", rendered)
                self.assertIn("COPY data.sha256 /run/earthdatabench/public-data.sha256", rendered)
                verifier_source = source.parent.parent / "tests/Dockerfile"
                verifier_target = Path(directory) / "Dockerfile.verifier"
                verifier_target.write_text(verifier_source.read_text())
                MODULE.make_verifier_image_payload_free(verifier_target)
                self.assertNotIn("COPY reference", verifier_target.read_text())

    def test_write_compose_combines_existing_mounts_and_read_only_payloads(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            public = root / "public"
            private = root / "private"
            public.mkdir()
            private.mkdir()
            compose = root / "docker-compose.yaml"
            # The production overlay parser accepts ID72's network-only file.
            tests_compose = root / "tests/docker-compose.yaml"
            tests_compose.parent.mkdir()
            tests_compose.write_text("services:\n  main:\n    network_mode: none\n")
            MODULE.write_compose(
                compose,
                [MODULE.mount(public, "/root/data"), MODULE.mount(private, "/tests/reference")],
            )
            document = json.loads(compose.read_text())
            volumes = document["services"]["main"]["volumes"]
            self.assertEqual([item["target"] for item in volumes], ["/root/data", "/tests/reference"])
            self.assertTrue(all(item["read_only"] for item in volumes))
            self.assertTrue(all(item["type"] == "bind" for item in volumes))
            MODULE.write_compose(tests_compose, [MODULE.mount(private, "/tests/reference")])
            verifier = json.loads(tests_compose.read_text())
            self.assertEqual(verifier["services"]["main"]["network_mode"], "none")

    def test_hf_layout_can_be_mounted_without_copying_scientific_payloads(self) -> None:
        repo = Path(__file__).resolve().parents[2]
        source = repo / "tasks/hydrology/camele-ivd-et"
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            task = root / "camele-ivd-et"
            shutil.copytree(source, task)

            public_input = task / "environment/data/input"
            public_input.mkdir(parents=True)
            payload = b"portable public fixture\n"
            (public_input / "fixture.txt").write_bytes(payload)
            digest = hashlib.sha256(payload).hexdigest()
            (task / "environment/data.sha256").write_text(f"{digest}  fixture.txt\n")

            public_case = root / "public/pub/hydrology/camele-ivd-et"
            private_case = root / "private/priv/hydrology/camele-ivd-et"
            public_case.mkdir(parents=True)
            private_case.mkdir(parents=True)
            (public_case / "data").symlink_to(public_input)
            (public_case / "data.sha256").symlink_to(task / "environment/data.sha256")
            (private_case / "reference").mkdir()
            (private_case / "reference/fixture.json").write_text("{}\n")
            (private_case / "solution").mkdir()
            replay = b"portable author replay fixture\n"
            (private_case / "solution/author-replay.tar").write_bytes(replay)
            replay_manifest = json.loads((task / "solution/replay.json").read_text())
            replay_manifest["archive_sha256"] = hashlib.sha256(replay).hexdigest()
            (task / "solution/replay.json").write_text(json.dumps(replay_manifest))

            runtime = root / "runtime"
            shutil.copytree(
                task,
                runtime,
                ignore=shutil.ignore_patterns(
                    "data", "reference", "input", "expert_product", "author-replay.tar"
                ),
            )
            environment = os.environ.copy()
            environment.update({
                "EDB_DOMAIN": "hydrology",
                "EDB_PUBLIC_ROOT": str(root / "public"),
                "EDB_PRIVATE_ROOT": str(root / "private"),
            })
            subprocess.run(
                [sys.executable, str(MODULE_PATH), str(task), str(runtime),
                 "--verify-public-hashes"],
                env=environment,
                check=True,
                capture_output=True,
                text=True,
            )
            manifest = json.loads((runtime / "mount-manifest.json").read_text())
            self.assertEqual(manifest["agent_mounts"][0]["target"], "/root/data")
            self.assertEqual(manifest["verifier_mounts"][0]["target"], "/tests/reference")
            self.assertTrue(manifest["agent_healthcheck"]["verifies_mounted_sha256"])
            self.assertIn("[environment.healthcheck]", (runtime / "task.toml").read_text())
            self.assertTrue((runtime / "solution/author-replay.tar").is_file())
            self.assertFalse((runtime / "environment/data").exists())
            self.assertFalse((runtime / "tests/reference").exists())

    def test_locked_runtime_uses_lock_target_and_packaged_os_release(self) -> None:
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            private_case = root / "priv/example/case"
            runtime_root = private_case / "runtime/root"
            (runtime_root / "bin").mkdir(parents=True)
            (runtime_root / "bin/python").write_text("python")
            os_release = private_case / "runtime/os-release"
            os_release.write_text("ID=example\n")
            reference = private_case / "reference"
            reference.mkdir()
            os_sha256 = hashlib.sha256(os_release.read_bytes()).hexdigest()
            (reference / "environment_lock.json").write_text(json.dumps({
                "python": {"executable": "/opt/frozen-runtime/bin/python"},
                "os_release_sha256": os_sha256,
            }))
            mounts = MODULE.locked_runtime_mounts(private_case, reference)
            self.assertEqual(
                [item["target"] for item in mounts],
                ["/opt/frozen-runtime", "/etc/os-release"],
            )
            self.assertEqual(mounts[0]["source"], str(runtime_root.resolve()))
            self.assertTrue(all(item["read_only"] for item in mounts))


if __name__ == "__main__":
    unittest.main()
