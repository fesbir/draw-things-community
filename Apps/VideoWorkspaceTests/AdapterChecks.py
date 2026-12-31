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
        attempt(ok, name=spec["name"], source=installed.as_uri(), metadata=base64.b64encode(metadata).decode())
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

    # A custom LoRA and its transparent decoder live together in the source
    # catalog. Probe the metadata paths without loading a network.
    origin = installed.parent
    decoder = origin / "alpha.ckpt"
    side = origin / "alpha.ckpt-tensordata"
    spec = dict(item, alternative_decoder=decoder.name,
                alternative_decoder_version="transparent", name="Alpha")
    def register(row):
        (origin / registry.name).write_text(json.dumps([row]))
    folder = root / "transparent"
    folder.mkdir()
    for wrong in [dict(spec, alternative_decoder="../alpha.ckpt"),
                  dict(spec, alternative_decoder=installed.name),
                  dict(spec, alternative_decoder_version="unknown"),
                  dict(spec, alternative_decoder_version=None), spec]:
        register(wrong)
        native(False, wrong)
    decoder.symlink_to(installed)
    native(False, spec)
    decoder.unlink()
    decoder.write_bytes(original_bytes)
    native(False, spec)
    decoder.unlink()
    def create_decoder(channels, external=False):
        with sqlite3.connect(decoder) as db:
            db.execute("CREATE TABLE tensors(name TEXT PRIMARY KEY,type INTEGER,format INTEGER,datatype INTEGER,dim BLOB,data BLOB)")
            for key, shape in [("conv_in", [32, 3, 3, 3]), ("latent_conv_in", [64, channels, 1, 1]),
                               ("mid", [512, 512, 3, 3]), ("conv_out", [4, 32, 3, 3])]:
                dims = struct.pack("<12i", *shape, *([0] * 8))
                kind = 1 | ((0x10000000 << 32) if external else 0)
                db.execute("INSERT INTO tensors VALUES(?,?,1,131072,?,?)",
                           (f"__decoder__[t-{key}-0-0]",kind,dims,bytes(16)))
    create_decoder(16)
    native(False, spec)
    decoder.unlink()
    create_decoder(4, external=True)
    native(False, spec)
    side.write_bytes(b"external")
    official_name = "transparent_vae_decoder_v1.0_f16.ckpt"
    forged = dict(spec,alternative_decoder=official_name)
    (origin / official_name).write_bytes(decoder.read_bytes())
    (origin / (official_name + "-tensordata")).write_bytes(side.read_bytes())
    register(forged)
    native(False, forged)
    register(spec)
    existing = folder / decoder.name
    existing.write_bytes(b"unrelated")
    native(False, spec)
    existing.unlink()
    (folder / installed.name).write_bytes(b"collision")
    native(False, spec)
    assert not existing.exists() and not (folder / side.name).exists()
    (folder / installed.name).unlink()
    native(True, spec)
    assert existing.read_bytes() == decoder.read_bytes()
    assert (folder / side.name).read_bytes() == side.read_bytes()
    identity = existing.stat().st_ino
    installed = origin / "second_lora.ckpt"
    installed.write_bytes(original_bytes)
    second = dict(spec, file=installed.name,name="Beta")
    register(second)
    side.write_bytes(b"different")
    native(False, second)
    side.write_bytes(b"external")
    native(True, second)
    assert existing.stat().st_ino == identity
    assert json.loads((folder / registry.name).read_text()) == [spec,second]
    assert installed.read_bytes() == original_bytes
    print("LoRA transparency, architecture, external data, rollback and shared decoder OK")
