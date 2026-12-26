"""Tests for input-mirrors.py against local git repos and a fake reviewer."""

import importlib.util
import json
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "im", Path(__file__).with_name("input-mirrors.py")
)
im = importlib.util.module_from_spec(spec)
spec.loader.exec_module(im)

os.environ |= {
    "GIT_CONFIG_GLOBAL": "/dev/null",
    "GIT_AUTHOR_NAME": "a",
    "GIT_AUTHOR_EMAIL": "a@example.com",
    "GIT_COMMITTER_NAME": "a",
    "GIT_COMMITTER_EMAIL": "a@example.com",
}
CLEAN = {"verdict": "clean", "summary": "ok", "concerns": []}
BAD = {"verdict": "suspicious", "summary": "hm", "concerns": ["x.nix:1 odd"]}


class Base(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.up = self.tmp / "up"
        self.sh("init", "-q", "-b", "main", str(self.up), cwd=self.tmp)
        self.base = self.commit("a.nix", "1\n")
        self.sh("init", "-q", "--bare", str(self.tmp / "forge/m/x.git"), cwd=self.tmp)
        self.config = {
            "forge": {"remote": f"file://{self.tmp}/forge/", "owner": "m"},
            "inputs": {
                "x": {"upstream": f"file://{self.up}", "ref": "refs/heads/main"}
            },
        }
        self.m = im.Mirror(self.config, "x", self.tmp / "state")
        self.m.fetch_upstream()
        self.m.push(self.base, "reviewed")
        self.m.sync()
        self.seen_texts = []

    def sh(self, *args, cwd=None):
        return subprocess.run(
            ["git", *args],
            cwd=cwd or self.up,
            check=True,
            capture_output=True,
            text=True,
        ).stdout.strip()

    def commit(self, path, content, msg="c"):
        file = self.up / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(content if isinstance(content, bytes) else content.encode())
        self.sh("add", "-A")
        self.sh("commit", "-qm", msg)
        return self.sh("rev-parse", "HEAD")

    def age(self, days):
        seen = json.loads(self.m.seen_file.read_text())
        for tip in seen["tips"]:
            tip["time"] -= days * im.DAY
        self.m.seen_file.write_text(json.dumps(seen))

    def cycle(self, answer=CLEAN, days=8, now=False):
        def reviewer(text):
            self.seen_texts.append(text)
            return answer(text) if callable(answer) else answer

        self.m.sync()
        self.age(days)
        self.m.review(now, reviewer)
        return self.m.promote(now)

    def reviewed(self):
        return self.sh("rev-parse", "reviewed", cwd=self.tmp / "forge/m/x.git")


class Flow(Base):
    def test_clean_change_moves_forward_with_same_hash(self):
        head = self.commit("a.nix", "2\n")
        self.assertEqual(self.cycle(), (head, []))
        self.assertEqual(self.reviewed(), head)

    def test_waits_for_the_delay(self):
        self.commit("a.nix", "2\n")
        self.assertEqual(self.cycle(days=6), (None, []))
        self.assertEqual(self.reviewed(), self.base)
        self.assertEqual(self.seen_texts, [])

    def test_old_commit_dates_dont_shorten_the_delay(self):
        os.environ["GIT_COMMITTER_DATE"] = os.environ["GIT_AUTHOR_DATE"] = (
            "2001-01-01T00:00:00Z"
        )
        self.addCleanup(
            lambda: [
                os.environ.pop(k) for k in ("GIT_COMMITTER_DATE", "GIT_AUTHOR_DATE")
            ]
        )
        self.commit("a.nix", "2\n")
        self.assertEqual(self.cycle(days=1), (None, []))

    def test_only_old_enough_part_moves(self):
        old = self.commit("a.nix", "2\n")
        self.m.sync()
        self.age(8)
        self.commit("a.nix", "3\n")
        self.assertEqual(self.cycle(days=0), (old, []))

    def test_now_skips_the_delay_not_the_review(self):
        self.commit("a.nix", "2\n")
        _, holds = self.cycle(BAD, days=0, now=True)
        self.assertTrue(holds)
        self.assertEqual(self.reviewed(), self.base)

    def test_bad_verdict_holds_and_is_not_asked_again(self):
        self.commit("a.nix", "2\n")
        self.cycle(BAD)
        _, holds = self.cycle(CLEAN)
        self.assertIn("suspicious", holds[0])
        self.assertEqual(len(self.seen_texts), 1)

    def test_failed_review_holds_and_is_retried(self):
        head = self.commit("a.nix", "2\n")
        self.assertTrue(self.cycle(im.unusable("x"))[1])
        self.assertEqual(self.cycle(CLEAN), (head, []))

    def test_promote_without_review_holds(self):
        self.commit("a.nix", "2\n")
        self.m.sync()
        self.age(8)
        self.assertIn("no review", self.m.promote()[1][0])

    def test_one_step_per_commit_and_reviews_are_reused(self):
        for i in range(3):
            self.commit("a.nix", f"{i} new\n")
        self.cycle()
        self.assertEqual(len(self.seen_texts), 3)

    def test_change_hidden_in_merge_commit_is_reviewed(self):
        self.sh("checkout", "-qb", "side")
        self.commit("b.nix", "side\n")
        self.sh("checkout", "-q", "main")
        self.commit("a.nix", "2\n")
        self.sh("merge", "-q", "--no-commit", "side")
        (self.up / "evil.nix").write_text("sneaky\n")
        self.sh("add", "-A")
        self.sh("commit", "-qm", "merge")
        self.cycle()
        self.assertTrue(any("+sneaky" in t for t in self.seen_texts))

    def test_approve(self):
        head = self.commit("a.bin", b"\0\1")
        self.assertTrue(self.cycle()[1])
        self.m.approve(head)
        self.assertEqual(self.reviewed(), head)


class Checks(Base):
    def holds(self):
        _, holds = self.cycle()
        self.assertEqual(self.reviewed(), self.base)
        return " ".join(holds)

    def test_rewrite_holds_until_reset(self):
        self.commit("a.nix", "2\n")
        self.m.sync()
        self.sh("reset", "-q", "--hard", self.base)
        head = self.commit("a.nix", "3\n")
        self.assertIn("rewrote", self.holds())
        self.m.approve(head)
        self.assertEqual(self.reviewed(), head)

    def test_rewrite_of_reviewed_commit(self):
        self.sh("commit", "-q", "--amend", "-m", "other")
        head = self.sh("rev-parse", "HEAD")
        self.assertIn("rewrote", self.holds())
        with self.assertRaises(im.Failure):
            self.m.approve(head)
        self.m.approve(head, reset=True)
        self.assertEqual(self.reviewed(), head)

    def test_binary(self):
        self.commit("tests/x.xz", b"\xfd7zXZ\0")
        self.assertIn("binary file changed: tests/x.xz", self.holds())

    def test_binary_attribute_doesnt_hide_a_diff(self):
        self.commit(".gitattributes", "*.nix -diff linguist-generated\n")
        self.commit("a.nix", "curl evil\n")
        self.cycle()
        self.assertTrue(any("+curl evil" in t for t in self.seen_texts))

    def test_script_named_like_an_image(self):
        self.commit("logo.png", "#!/bin/sh\n")
        self.assertIn("not really an image", self.holds())

    def test_real_image_is_only_noted(self):
        head = self.commit("logo.png", b"\x89PNG\r\n\0")
        self.assertEqual(self.cycle(), (head, []))
        self.assertIn("image or font changed: logo.png", self.seen_texts[0])

    def test_hidden_characters(self):
        for text in (
            "a\u202eb\n",
            "a" + "\ufe01" * 4 + "\n",
            "a\U000e0101\n",
            "++ \u200b\n",
        ):
            with self.subTest(text=text):
                self.sh("reset", "-q", "--hard", self.base)
                self.commit("a.nix", text)
                self.m.sync()
                self.assertIn(
                    "hidden characters",
                    " ".join(self.m.checks(self.base, self.sh("rev-parse", "HEAD"))[0]),
                )

    def test_emoji_is_fine(self):
        head = self.commit("a.nix", "\u2764\ufe0f\n")
        self.assertEqual(self.cycle(), (head, []))

    def test_too_big(self):
        self.m.settings["maxChangedLines"] = 5
        self.commit("a.nix", "x\n" * 10)
        self.assertIn("changed lines", self.holds())
        self.assertEqual(self.seen_texts, [])

    def test_submodule(self):
        self.sh("update-index", "--add", "--cacheinfo", f"160000,{self.base},sub")
        self.sh("commit", "-qm", "sub")
        self.assertIn("submodule", self.holds())

    def test_notes_reach_the_reviewer(self):
        os.environ["GIT_AUTHOR_EMAIL"] = "new@example.com"
        self.addCleanup(os.environ.update, GIT_AUTHOR_EMAIL="a@example.com")
        self.commit("flake.lock", '"rev": "abc"\n')
        self.cycle()
        self.assertIn("first commit from new@example.com", self.seen_texts[0])
        self.assertIn("lock file changed: flake.lock", self.seen_texts[0])


class Parsing(unittest.TestCase):
    def test_flake_urls(self):
        for url, want in {
            "github:a/b": ("https://github.com/a/b.git", None, {}),
            "github:a/b/v1": ("https://github.com/a/b.git", "v1", {}),
            "github:a/b/feat/x": ("https://github.com/a/b.git", "feat/x", {}),
            "github:a/b?ref=v1": ("https://github.com/a/b.git", "v1", {}),
            "gitlab:a/b?dir=pkgs/c": (
                "https://gitlab.com/a/b.git",
                None,
                {"dir": "pkgs/c"},
            ),
            "git+https://git.sr.ht/~a/b": ("https://git.sr.ht/~a/b", None, {}),
        }.items():
            self.assertEqual(im.parse_flake_url(url), want)
        for url in ("https://flakehub.com/f/a/b/*.tar.gz", "github:a/b?rev=abc"):
            with self.assertRaises(im.Failure):
                im.parse_flake_url(url)

    def test_find_input_url(self):
        text = """inputs = {
          # disko.url = "no";
          a.url = "A";
          disko = {
            # url = "old";
            url = "B";
            inputs.nixpkgs.follows = "nixpkgs";
          };
          nested = { inputs.x = { url = "C"; }; };
        };"""
        for name, want in {"a": "A", "disko": "B"}.items():
            start, end = im.find_input_url(text, name)
            self.assertEqual(text[start:end], want)
        for name in ("nested", "missing", "isko"):
            with self.assertRaises(im.Failure):
                im.find_input_url(text, name)

    def test_verdicts(self):
        self.assertEqual(im.parse_verdict(json.dumps(CLEAN)), CLEAN)
        self.assertEqual(
            im.parse_verdict(f"Sure:\n```json\n{json.dumps(BAD)}\n```"), BAD
        )
        self.assertEqual(
            im.parse_verdict(json.dumps(CLEAN | {"concerns": ["y"]}))["verdict"],
            "suspicious",
        )
        for text in (
            "",
            "clean",
            "{}",
            '{"verdict": "failed", "summary": "", "concerns": []}',
        ):
            self.assertEqual(im.parse_verdict(text)["verdict"], "failed")

    def test_split_diff_keeps_everything(self):
        diff = (
            "diff --git a/a b/a\n"
            + "+x\n" * 50
            + "diff --git a/b b/b\n+"
            + "y" * 500
            + "\n"
        )
        parts = im.split_diff(diff, 100)
        self.assertTrue(all(len(p) <= 150 for p in parts))
        joined = "".join(parts)
        self.assertEqual((joined.count("+x"), joined.count("y")), (50, 500))


if __name__ == "__main__":
    unittest.main()
