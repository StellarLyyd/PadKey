#!/usr/bin/env python3
from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def load_reference_text(references_json: Path, reference_audio: Path) -> str:
    try:
        references = json.loads(references_json.read_text(encoding="utf-8"))
    except Exception:
        references = []

    reference_path = str(reference_audio)
    for item in references:
        if item.get("audioPath") == reference_path:
            transcript = str(item.get("transcript", "")).strip()
            if transcript:
                return transcript
            prompt = str(item.get("prompt", "")).strip()
            if prompt:
                return prompt

    return "This is my PadKey voice reference sample."


def run_checked(command: list[str]) -> None:
    process = subprocess.run(command, text=True, capture_output=True)
    if process.returncode != 0:
        output = "\n".join(part for part in [process.stdout, process.stderr] if part)
        raise RuntimeError(output.strip() or f"Command failed: {' '.join(command)}")


def main() -> int:
    parser = argparse.ArgumentParser(description="PadKey local learned-voice preview helper")
    parser.add_argument("--text-file", required=True)
    parser.add_argument("--reference", required=True)
    parser.add_argument("--references-json", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--model", default="lucasnewman/f5-tts-mlx")
    parser.add_argument("--quantization", default="4")
    args = parser.parse_args()

    text_file = Path(args.text_file)
    reference = Path(args.reference)
    references_json = Path(args.references_json)
    output = Path(args.output)

    if shutil.which("ffmpeg") is None:
        raise RuntimeError("ffmpeg is required for PadKey voice preview. Install it with Homebrew.")
    if not text_file.exists():
        raise RuntimeError(f"Preview text file is missing: {text_file}")
    if not reference.exists():
        raise RuntimeError(f"Reference audio is missing: {reference}")

    text = text_file.read_text(encoding="utf-8").strip()
    if not text:
        raise RuntimeError("Preview text is empty.")

    ref_text = load_reference_text(references_json, reference)
    output.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="padkey-f5tts-") as temp_dir:
        converted_ref = Path(temp_dir) / "reference-24khz.wav"
        run_checked([
            "ffmpeg",
            "-y",
            "-hide_banner",
            "-loglevel",
            "error",
            "-i",
            str(reference),
            "-ac",
            "1",
            "-ar",
            "24000",
            "-sample_fmt",
            "s16",
            "-t",
            "10",
            str(converted_ref),
        ])

        command = [
            sys.executable,
            "-m",
            "f5_tts_mlx.generate",
            "--text",
            text,
            "--ref-audio",
            str(converted_ref),
            "--ref-text",
            ref_text,
            "--output",
            str(output),
            "--q",
            args.quantization,
        ]
        if args.model:
            command.extend(["--model", args.model])
        run_checked(command)

    if not output.exists():
        raise RuntimeError("F5-TTS-MLX finished without creating the preview WAV.")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(str(exc), file=sys.stderr)
        raise SystemExit(1)
