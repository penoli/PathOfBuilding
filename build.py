#!/usr/bin/env python3
"""Builds the patched Path of Building from the newest official release.

  build.py prepare --repo OWNER/NAME [--force]   make the patched version in ./work
  build.py publish                               push it to the "patched" branch

The patches are made against the official commit in patches/BASE, and are moved to the newest
official release with a three-way merge. If that conflicts, nothing is published.
"""
import argparse
import hashlib
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent
WORK = ROOT / "work"
UPSTREAM = os.environ.get("UPSTREAM_URL", "https://github.com/PathOfBuildingCommunity/PathOfBuilding.git")
UPSTREAM_RAW = "https://raw.githubusercontent.com/PathOfBuildingCommunity/PathOfBuilding/"
BRANCH = "patched"
NAME, EMAIL = "github-actions[bot]", "41898282+github-actions[bot]@users.noreply.github.com"


def git(*args, check=True, env=None, cwd=WORK):
    result = subprocess.run(["git", *args], cwd=cwd, capture_output=True, text=True, encoding="utf-8",
                            env={**os.environ, **(env or {})})
    if check and result.returncode:
        sys.exit(f"git {' '.join(args)} failed:\n{result.stdout}{result.stderr}")
    return result.stdout.strip() if check else result


def patch_files():
    return sorted((ROOT / "patches").glob("*.patch"))


def patch_hash():
    digest = hashlib.sha1()
    for path in [ROOT / "build.py", ROOT / "patches" / "BASE", *patch_files()]:
        digest.update(path.read_bytes().replace(b"\r\n", b"\n"))
    return digest.hexdigest()


def output(**values):
    if "GITHUB_OUTPUT" in os.environ:
        with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as file:
            file.writelines(f"{key}={value}\n" for key, value in values.items())
    print(values)


def update_manifest(repo, upstream):
    """Point the updater at this repository, and give it the checksums of the patched files."""
    path = WORK / "manifest.xml"
    text = path.read_bytes().decode("utf-8")
    if UPSTREAM_RAW not in text:
        sys.exit("The official manifest.xml has an unexpected format")
    text = text.replace(UPSTREAM_RAW, f"https://raw.githubusercontent.com/{repo}/")
    for line in git("diff", "--cached", "--name-status", "--no-renames", upstream, "--", "src", "runtime").splitlines():
        status, name = line.split("\t")
        if status == "D" or not name.startswith("src/"):
            sys.exit(f"Patches can only change or add files in src: {name}")
        data = (WORK / name).read_bytes()
        if b"\0" not in data:
            # the official checksums are of files with Windows line endings
            data = re.sub(rb"\r\n?|\n", b"\r\n", data)
        sha1 = hashlib.sha1(data).hexdigest()
        short = name.removeprefix("src/")
        entry = f'<File name="{short}" part="program" sha1="{sha1}" />'
        text, count = re.subn(rf'<File name="{re.escape(short)}" part="program" sha1="\w+" ?/>', entry, text)
        if count == 0 and status == "A":
            text = text.replace("</PoBVersion>", f"\t{entry}\n</PoBVersion>")
        elif count != 1:
            sys.exit(f"{name} is in the official manifest.xml {count} times")
    path.write_bytes(text.encode("utf-8"))
    git("add", "manifest.xml")
    return re.search(r'<Version number="([^"]+)"', text)[1]


def prepare(repo, force):
    if WORK.exists():
        sys.exit(f"{WORK} already exists, delete it first")
    WORK.mkdir()
    git("init", "-q")
    for key, value in {"core.autocrlf": "false", "core.longpaths": "true", "user.name": NAME, "user.email": EMAIL}.items():
        git("config", key, value)
    git("remote", "add", "upstream", UPSTREAM)
    origin = os.environ.get("ORIGIN_URL", f"https://github.com/{repo}.git")
    git("remote", "add", "origin", origin)

    upstream = git("ls-remote", "upstream", "refs/heads/master").split()[0]
    state = f"Upstream: {upstream}\nPatches: {patch_hash()}"
    parent = None
    if git("ls-remote", "origin", f"refs/heads/{BRANCH}"):
        git("fetch", "-q", "--depth=1", "--filter=blob:none", "origin", BRANCH)
        parent = git("rev-parse", "FETCH_HEAD")
        if state in git("log", "-1", "--format=%B", parent) and not force:
            output(changed="false")
            return

    base = (ROOT / "patches" / "BASE").read_text().strip()
    git("fetch", "-q", "--depth=1", "--filter=blob:none", "upstream", base, upstream)
    # commit the patches on top of the version they were made for, without checking it out
    index = {"GIT_INDEX_FILE": str(WORK / ".git" / "patch-index")}
    git("read-tree", base, env=index)
    for path in patch_files():
        git("apply", "--cached", "--whitespace=nowarn", str(path), env=index)
    patches = git("commit-tree", git("write-tree", env=index), "-p", base, "-m", "Patches")

    git("checkout", "-q", "--detach", upstream)
    result = git("cherry-pick", "--no-commit", patches, check=False)
    if result.returncode:
        conflicts = git("diff", "--name-only", "--diff-filter=U")
        sys.exit("The new official version changed the same code as our patches, so they need to be updated by hand."
                 f"\nConflicting files:\n{conflicts}\n{result.stderr}")
    version = update_manifest(repo, upstream)
    # the official workflows should not run here
    git("rm", "-r", "-q", "--ignore-unmatch", ".github")
    message = f"Path of Building {version} with patches\n\n{state}"
    commit = git("commit-tree", git("write-tree"), *(["-p", parent] if parent else []), "-m", message)
    git("checkout", "-q", "--detach", commit)
    output(changed="true", version=version)


def publish():
    git("push", "origin", f"HEAD:refs/heads/{BRANCH}")
    print("Published", git("rev-parse", "HEAD"))


parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
commands = parser.add_subparsers(dest="command", required=True)
command = commands.add_parser("prepare")
command.add_argument("--repo", required=True)
command.add_argument("--force", action="store_true")
commands.add_parser("publish")
args = parser.parse_args()
if args.command == "prepare":
    prepare(args.repo, args.force)
else:
    publish()
