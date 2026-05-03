#!/usr/bin/env python3
"""End to end test for the VoxCPM service (voice cloning).

What it does:
  1. Connects to Gradio at http://127.0.0.1:7863
  2. Calls /generate with a short text and a reference WAV
  3. Validates that a non empty WAV came back
  4. Reports generation time

Exits 0 on success, 1 on failure.
"""

import argparse
import os
import shutil
import sys
import time
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--url", default=os.environ.get("VOXCPM_URL", "http://127.0.0.1:7863"))
    parser.add_argument(
        "--text",
        default="Quick brown fox jumps over the lazy dog. Voice cloning test on Apple GPU using VoxCPM.",
    )
    parser.add_argument(
        "--ref-audio",
        default=os.environ.get("VOXCPM_REF_AUDIO", ""),
        help="Reference WAV used for cloning (required).",
    )
    parser.add_argument(
        "--ref-text",
        default="",
        help="Transcript of the reference WAV. If empty, VoxCPM auto-transcribes via SenseVoice.",
    )
    parser.add_argument(
        "--control",
        default="",
        help="Control instruction in natural language. e.g. 'warm voice, calm pacing'. Empty = take cues from reference.",
    )
    parser.add_argument("--cfg", type=float, default=2.0, help="CFG guidance (1.0-3.0). Default 2.0.")
    parser.add_argument("--dit-steps", type=int, default=10, help="Diffusion timesteps (1-50). Higher = better/slower.")
    parser.add_argument("--normalize", action="store_true", help="Normalize text (recommended).")
    parser.add_argument("--out", default="test-output.wav")
    parser.add_argument("--min-bytes", type=int, default=10_000)
    args = parser.parse_args()

    try:
        from gradio_client import Client, handle_file
    except ImportError:
        print("ERROR: gradio_client not installed.", file=sys.stderr)
        return 1

    if not args.ref_audio or not Path(args.ref_audio).exists():
        print(f"ERROR: reference audio not found: {args.ref_audio!r}", file=sys.stderr)
        return 1

    print(f"-> connecting to {args.url}")
    try:
        client = Client(args.url, verbose=False)
    except Exception as e:
        print(f"ERROR: could not connect: {e}", file=sys.stderr)
        return 1

    show_prompt = bool(args.ref_text)
    print(f"-> generating audio (ref={args.ref_audio}, {len(args.text)} chars, cfg={args.cfg}, dit_steps={args.dit_steps})")
    t0 = time.perf_counter()
    try:
        # Inputs (matching app.py run_btn.click order):
        # text, control_instruction, reference_wav, show_prompt_text,
        # prompt_text, cfg_value, DoNormalizeText, DoDenoisePromptAudio, dit_steps
        result = client.predict(
            args.text,
            args.control,
            handle_file(args.ref_audio),
            show_prompt,
            args.ref_text,
            args.cfg,
            args.normalize,
            False,         # DoDenoisePromptAudio
            args.dit_steps,
            api_name="/generate",
        )
    except Exception as e:
        print(f"ERROR during call: {e}", file=sys.stderr)
        return 1
    elapsed = time.perf_counter() - t0

    # /generate returns a single audio filepath (string)
    src_path = result if isinstance(result, str) else (result[0] if result else None)
    if not src_path:
        print(f"ERROR: response had no audio. result={result!r}", file=sys.stderr)
        return 1

    src = Path(src_path)
    if not src.exists():
        print(f"ERROR: returned audio file does not exist: {src}", file=sys.stderr)
        return 1

    size = src.stat().st_size
    if size < args.min_bytes:
        print(f"ERROR: WAV too small ({size} bytes < {args.min_bytes})", file=sys.stderr)
        return 1

    dest = Path(args.out).resolve()
    shutil.copy(src, dest)

    print()
    print(f"  OK audio:      {dest}")
    print(f"  OK size:       {size:,} bytes")
    print(f"  OK time:       {elapsed:.2f}s")
    if elapsed > 0:
        chars_per_sec = len(args.text) / elapsed
        print(f"  OK throughput: {chars_per_sec:.1f} chars/s")
    return 0


if __name__ == "__main__":
    sys.exit(main())
