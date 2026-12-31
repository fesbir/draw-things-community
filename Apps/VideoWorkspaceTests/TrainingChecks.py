"""Run only the offline CLI dry run. Never start training or download model files."""
import base64
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import uuid
import zlib


def chunk(key, data):
    return struct.pack(">I", len(data)) + key + data + struct.pack(">I", zlib.crc32(key + data))


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    images, models = root / "images", root / "models"
    images.mkdir()
    models.mkdir()
    plan = dict(id=str(uuid.uuid4()), model="flux_2_klein_4b_q6p.ckpt", dataset=images.as_uri(),
                name="Example", trigger="test", steps=200, rank=16, rate=0.0001, scale=1,
                width=512, height=768, aspect=True, accumulation=1, warmup=0, saveEvery=50,
                seed=42, memory="balanced", streamed=False, orthogonal=False, dropout=0.1)

    def check(ok=True, expected=(), **overrides):
        request = dict(plan=dict(plan, **overrides), directory=models.as_uri())
        data = base64.b64encode(json.dumps(request).encode()) + b"\n"
        result = subprocess.run([sys.argv[1], "--workspace-peft-check"], input=data,
                                cwd=root, capture_output=True, timeout=30)
        text = result.stdout.decode()
        assert result.returncode == (0 if ok else 1), (result.returncode, text[:300], result.stderr[:400])
        assert not list(models.iterdir()), "Dry run changed models directory"
        if ok:
            assert "Dry run completed" in text and "Resolution: 512x768" in text and "Training steps: 200" in text
            for diagnostic in expected:
                assert diagnostic in text, (diagnostic, text[:500])
            return json.loads(base64.b64decode(text.split("PEFT_REVIEW ")[1].splitlines()[0]))
        assert "PEFT_ERROR" in text

    check(False)
    png = (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 64, 64, 8, 2, 0, 0, 0)) +
           chunk(b'IDAT', zlib.compress((b'\0' + b'\x80\xff\x11' * 64) * 64)) + chunk(b'IEND', b''))
    (images / "one.png").write_bytes(png)
    (images / "two.png").write_bytes(png)
    (images / "one.txt").write_text("sample")
    schedule = dict(minimum=0, restarts=200, noise=0.05, shift=1, start=0, end=1, length=512)
    review = check()
    configured = check(schedule=schedule)
    assert configured["plan"]["schedule"] == schedule
    logs = root / "events"
    logs.mkdir()
    check(layers=[3, 5], indices="0-2, 2, 24", scales=[256, 384],
          tensorBoard=logs.as_uri(), ema=dict(lower=0.05, upper=0.1),
          expected=["Trainable keys: 16", "Additional scales: 2", "TensorBoard: true, export EMA: true"])
    assert not list(logs.iterdir())
    check(layers=[4], indices="0,4", expected=["Trainable keys: 6"])
    check(False, layers=[4], indices="5-8")
    check(False, layers=[2], indices="1")
    check(False, layers=[])
    check(False, layers=[9])
    for indices in ["25", "1-0", "0,,1", "-1", "0-100000000", "0-1-2", "ABC"]:
        check(False, indices=indices)
    for scales in [[128, 128], [160], [640], [-256]]:
        check(False, scales=scales)
    check(False, ema=dict(lower=0, upper=0.1))
    check(False, ema=dict(lower=0.2, upper=0.1))
    check(False, tensorBoard=(root / "missing").as_uri())
    print("FLUX.2 selective keys, multiscale, EMA and TensorBoard dry run OK")
    for change in [dict(minimum=0.002), dict(restarts=0), dict(start=1), dict(end=-1), dict(length=513)]:
        check(False, schedule={**schedule, **change})
    assert review["images"] == 2 and review["captions"] == 1 and review["missing"]
    (images / "two.txt").write_text("another example")
    updated = check(aspect=False, orthogonal=True, streamed=True, memory="minimal")
    assert updated["captions"] == 2 and updated["signature"] != review["signature"]
    check(False, width=511)
    check(False, rank=0)
    check(False, model="minimax_h3_ref2va_i4x.ckpt")
    check(False, resume="unregistered_20_lora_f32.ckpt")
    (images / "one.jpg").write_bytes(png)
    check(False)
    (images / "one.jpg").unlink()
    (images / "broken.png").write_bytes(b"invalid")
    check(False)
    print("LoRA CLI dry run, dataset, captions, digest, missing files and invalid settings OK")
