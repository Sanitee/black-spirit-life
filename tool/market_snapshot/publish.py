"""Publish only validated regional market files, keeping the previous region on failure."""
import gzip
import json
from pathlib import Path
import os
import subprocess
import sys
import time


def git(*args, body=None, check=True):
    return subprocess.run(["git", *args], input=body, capture_output=True, check=check).stdout.strip()


def main(directory):
    ref = "refs/remotes/origin/market-snapshots"
    parent = git("rev-parse", "--verify", "-q", ref, check=False).decode()
    index = Path(os.environ["RUNNER_TEMP"]) / "market-publish-index"
    os.environ["GIT_INDEX_FILE"] = str(index)
    if parent:
        git("read-tree", parent)
    else:
        git("read-tree", "--empty")
    valid = 0
    for region in ("eu", "na"):
        path = directory / (region + ".json.gz")
        if not path.is_file():
            continue
        raw = path.read_bytes()
        data = json.loads(gzip.decompress(raw))
        now = int(time.time() * 1000)
        if (data.get("region") != region or data.get("version") != 1
                or not any(now - 86400000 <= row[0] <= now + 60000 for row in data["items"].values())):
            continue
        sha = git("hash-object", "-w", "--stdin", body=raw).decode()
        git("update-index", "--add", "--cacheinfo", "100644", sha, "v1/" + path.name)
        valid += 1
    if not valid:
        print("No new verified regional listings to publish.")
        return
    tree = git("write-tree").decode()
    if parent and tree == git("rev-parse", parent + "^{tree}").decode():
        return
    commit = git("-c", "user.name=Black Spirit Life Market",
                 "-c", "user.email=41898282+github-actions[bot]@users.noreply.github.com",
                 "commit-tree", tree, *(["-p", parent] if parent else []),
                 "-m", "Update verified regional market readings").decode()
    subprocess.run(["git", "push", "origin", commit + ":refs/heads/market-snapshots"], check=True)
    git("update-ref", ref, commit)
    print("Published", valid, "regional file(s).")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
