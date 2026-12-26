#!/usr/bin/env python3
"""Check deep libretro harness logs against expected-results.tsv."""

import argparse
import re
import sys
from pathlib import Path


MANIFEST = Path(__file__).resolve().with_name("expected-results.tsv")
SERIALIZED_SIZE = re.compile(r"^serialize_size=(\d+)$", re.MULTILINE)
EXIT_STATUS = re.compile(r"^exit=(\d+)$", re.MULTILINE)
RESULT = re.compile(
    r"^frames=(\d+) video_digest=([0-9a-f]{16}) replay=([0-9a-f]{16}) "
    r"deterministic=(yes|NO) audio_a=(\d+) audio_b=(\d+) "
    r"framebuffer=(\d+x\d+) fmt=(\d+)$",
    re.MULTILINE,
)


def load_manifest(path):
    rows = []
    with path.open(encoding="utf-8") as source:
        for line_number, raw_line in enumerate(source, 1):
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            fields = line.split("\t")
            if len(fields) != 9:
                raise SystemExit(f"{path}:{line_number}: expected 9 fields")
            (
                core,
                expected_exit,
                state_bytes,
                video_digest,
                framebuffer,
                pixel_format,
                audio_a,
                audio_b,
                audio_policy,
            ) = fields
            rows.append(
                {
                    "core": core,
                    "exit": int(expected_exit),
                    "state_bytes": int(state_bytes),
                    "video_digest": video_digest,
                    "framebuffer": framebuffer,
                    "pixel_format": int(pixel_format),
                    "audio_a": int(audio_a),
                    "audio_b": int(audio_b),
                    "audio_policy": audio_policy,
                }
            )
    return rows


def check_core(row, result_dir):
    core = row["core"]
    log_path = result_dir / f"{core}.txt"
    if not log_path.is_file():
        return None, [f"missing {log_path}"]
    text = log_path.read_text(encoding="utf-8", errors="replace")

    errors = []
    exit_matches = EXIT_STATUS.findall(text)
    if not exit_matches or int(exit_matches[-1]) != row["exit"]:
        actual = exit_matches[-1] if exit_matches else "missing"
        errors.append(f"process exit {actual}, expected {row['exit']}")

    size_matches = SERIALIZED_SIZE.findall(text)
    if not size_matches or int(size_matches[-1]) != row["state_bytes"]:
        actual = size_matches[-1] if size_matches else "missing"
        errors.append(f"state size {actual}, expected {row['state_bytes']}")

    result_matches = RESULT.findall(text)
    if not result_matches:
        errors.append("missing completed 40-frame replay line")
        return None, errors

    frames, digest, replay, deterministic, audio_a, audio_b, framebuffer, pixel_format = result_matches[-1]
    audio_a, audio_b, pixel_format = int(audio_a), int(audio_b), int(pixel_format)
    if int(frames) != 40:
        errors.append(f"measured {frames} frames, expected 40")
    if deterministic != "yes" or digest != replay:
        errors.append(f"state replay diverged: {digest} != {replay}")
    if digest != row["video_digest"]:
        errors.append(f"video digest {digest}, expected {row['video_digest']}")
    if framebuffer != row["framebuffer"]:
        errors.append(f"framebuffer {framebuffer}, expected {row['framebuffer']}")
    if pixel_format != row["pixel_format"]:
        errors.append(f"pixel format {pixel_format}, expected {row['pixel_format']}")
    if row["audio_policy"] == "exact":
        if (audio_a, audio_b) != (row["audio_a"], row["audio_b"]):
            errors.append(
                f"audio samples {audio_a}/{audio_b}, expected {row['audio_a']}/{row['audio_b']}"
            )
    elif row["audio_policy"] == "boundary_one":
        if sorted((audio_a, audio_b)) != sorted((row["audio_a"], row["audio_b"])):
            errors.append(
                f"audio samples {audio_a}/{audio_b}, expected boundary pair "
                f"{row['audio_a']}/{row['audio_b']}"
            )
    else:
        errors.append(f"unknown audio policy {row['audio_policy']}")

    observed = {
        "state_bytes": int(size_matches[-1]) if size_matches else None,
        "video_digest": digest,
        "framebuffer": framebuffer,
        "pixel_format": pixel_format,
        "audio_a": audio_a,
        "audio_b": audio_b,
    }
    return observed, errors


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("results", nargs="?", type=Path, default=Path(__file__).resolve().parent / "out/results")
    parser.add_argument("--manifest", type=Path, default=MANIFEST)
    arguments = parser.parse_args()

    rows = load_manifest(arguments.manifest)
    failures = 0
    print("core\tresult\tstate_bytes\tvideo_digest\toutput\taudio_a/b")
    for row in rows:
        observed, errors = check_core(row, arguments.results)
        core = row["core"]
        if errors:
            failures += 1
            print(f"{core}\tFAIL")
            for error in errors:
                print(f"  {error}")
            continue
        print(
            f"{core}\tPASS\t{observed['state_bytes']}\t{observed['video_digest']}\t"
            f"{observed['framebuffer']}/{observed['pixel_format']}\t"
            f"{observed['audio_a']}/{observed['audio_b']}"
        )
    if failures:
        print(f"{failures} of {len(rows)} core checks failed", file=sys.stderr)
        raise SystemExit(1)
    print(f"all {len(rows)} AArch64 libretro deep checks passed")


if __name__ == "__main__":
    main()
