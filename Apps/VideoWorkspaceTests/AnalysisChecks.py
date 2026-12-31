"""Exercise the local image analysis helper without inference, model downloads or personal media."""
import json
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path


def chunk(tag, payload):
    return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload))


def invoke(request, prepare=False):
    flag = "--workspace-analysis-preflight" if prepare else "--workspace-analysis"
    return subprocess.run([sys.argv[1], flag], input=json.dumps(request),
                          capture_output=True, text=True, timeout=30)


with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    image = root / 'test.png'
    image.write_bytes(b'\x89PNG\r\n\x1a\n' +
                      chunk(b'IHDR', struct.pack('>IIBBBBB', 64, 128, 8, 2, 0, 0, 0)) +
                      chunk(b'IDAT', zlib.compress((b'\0' + b'\x80\xff\x11' * 64) * 128)) +
                      chunk(b'IEND', b''))
    base = dict(directory=root.as_uri(), image=image.as_uri())
    models = [
        (None, 'qwen_3.5_4b_i8x.ckpt', None),
        ('opt_2.7b_q6p.ckpt', 'blip2_eva_vit_q8p.ckpt', 'BLIP2 364x364'),
        ('moondream1_q6p.ckpt', 'siglip_384_q8p.ckpt', '1 378x378'),
        ('moondream2_q6p.ckpt', 'siglip_384_q8p.ckpt', '240306 378x378'),
        ('moondream2_240520_q6p.ckpt', 'siglip_384_240520_q8p.ckpt', '240520 378x378 + 756x378'),
        (None, 'clip_vit_l14_f16.ckpt', None),
    ]
    for interpreter, file, expected in models:
        (root / file).write_bytes(b'invalid')
        request = dict(base, interpreter=interpreter, prompt='test' if file.startswith('clip_') else None)
        result = invoke(request)
        assert result.returncode == 1 and file in result.stdout and 'integridad' in result.stdout, result
        print('Rejected invalid', file)
        if expected and '.app/Contents/MacOS/' in sys.argv[1]:
            prepared = invoke(request, prepare=True)
            assert prepared.returncode == 0 and prepared.stdout == expected, prepared
            print('Tokenizer and preprocessing OK', expected)
    for model, prompt in [('../custom.ckpt', None), ('opt_2.7b_q6p.ckpt', 'test')]:
        result = invoke(dict(base, interpreter=model, prompt=prompt))
        assert result.returncode == 1 and 'incompatible' in result.stdout, result
    print("Unknown interpreter and mixed CLIP requests rejected")
