"""Convert synthetic low-rank tensors in a disposable directory. No inference."""
import json
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    folder = root / "models"
    folder.mkdir()
    source = root / "sample.safetensors"
    stem = "lora_unet_down_blocks_1_attentions_0_transformer_blocks_0_attn2_to_k."
    tensors = {}
    data = bytearray()
    for key, shape in [("lora_down.weight", [2, 768]), ("lora_up.weight", [640, 2])]:
        offset = len(data)
        data += struct.pack("<f", 0.025) * (shape[0] * shape[1])
        tensors[stem + key] = dict(dtype="F32", shape=shape, data_offsets=[offset, len(data)])
    header = json.dumps(tensors).encode()
    header += b" " * (-len(header) % 8)
    source.write_bytes(struct.pack("<Q", len(header)) + header + data)
    registry = folder / "custom_lora.json"
    original = dict(name="Existing", file="existing.ckpt", version="v1", prefix="", extra=42)
    registry.write_text(json.dumps([original]))

    def attempt(ok, **options):
        plan = dict(directory=folder.as_uri(), source=source.as_uri(), name="Test",
                    family="", trigger="word", scale=0.5)
        plan.update(options)
        before = {p.name: p.read_bytes() for p in folder.iterdir()}
        proc = subprocess.run([sys.argv[1], "--workspace-lora"], cwd=root, capture_output=True,
                              input=json.dumps(plan).encode(), timeout=60)
        assert proc.returncode == (0 if ok else 1), (proc.returncode, proc.stdout[:400], proc.stderr[:450])
        if not ok:
            assert before == {p.name: p.read_bytes() for p in folder.iterdir()}

    attempt(False, scale=0)
    attempt(False, family="unknown")
    attempt(True)
    first, item = json.loads(registry.read_text())
    assert first == original and item["version"] == "v1" and item["prefix"] == "word"
    assert (folder / item["file"]).stat().st_size > 0
    attempt(False)
    attempt(True, name="Forced", family="v1")
    source.write_bytes(b"bad")
    attempt(False, name="Broken")
    import base64
    installed = folder / item["file"]
    original_bytes = installed.read_bytes()
    folder = root / "second"
    folder.mkdir()
    def native(ok, spec):
        metadata = json.dumps(spec, sort_keys=True, separators=(",", ":")).encode()
        attempt(ok, source=installed.as_uri(), metadata=base64.b64encode(metadata).decode())
    native(False, dict(item, prefix="changed"))
    import sqlite3
    with sqlite3.connect(installed) as db:
        db.execute("delete from tensors where name like '%up__'")
    db.close()
    native(False, item)
    installed.write_bytes(original_bytes)
    native(True, item)
    native(False, item)
    assert json.loads((folder / registry.name).read_text()) == [item]
    assert (folder / installed.name).read_bytes() == installed.read_bytes() == original_bytes
    print("LoRA native copy, metadata and source integrity OK")
    print("LoRA auto-detection, conversion, family selection, duplicate and invalid data checks OK")
