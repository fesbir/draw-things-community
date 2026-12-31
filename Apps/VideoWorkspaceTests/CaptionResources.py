"""Prepare verified tokenizer assets before signing. No checkpoint or user directory is read."""
import hashlib
from pathlib import Path
import sys
import urllib.request

OPT = "https://huggingface.co/facebook/opt-2.7b/resolve/905a4b602cda5c501f1b3a2650a4152680238254/"
MOON = "https://huggingface.co/vikhyatk/moondream2/resolve/af5f98991c2661d0c4448ff6c2fb3c19e74f1c02/"
FILES = [
    ("opt.json", OPT + "vocab.json", "06b4d46c8e752d410213d9548eb27a54db70fda0319b6271fb8d59dead5e1cab"),
    ("phi.json", MOON + "vocab.json", "3ba3c3109ff33976c4bd966589c11ee14fcaa1f4c9e5e154c2ed7f99d80709e7"),
    ("phi.txt", MOON + "merges.txt", "1ce1664773c50f3e0cc8842619a93edc4624525b728b188a9e0be33b7726adc5"),
]


def prepare(folder):
    folder.mkdir(parents=True, exist_ok=True)
    for name, url, expected in FILES:
        path = folder / name
        if path.exists():
            data = path.read_bytes()
        else:
            with urllib.request.urlopen(url, timeout=30) as response:
                data = response.read(2_000_000)
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError("Unexpected vocabulary digest: " + name)
        if not path.exists():
            with path.open("xb") as handle:
                handle.write(data)
        print("Verified", name)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Pass the app's Contents/Resources/CaptionTokens directory")
    prepare(Path(sys.argv[1]))
