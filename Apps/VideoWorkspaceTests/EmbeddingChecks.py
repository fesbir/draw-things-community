"""Offline conversion, tensor readback, tokenization and registry checks."""
import json
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


def exercise(folder, dims, word, expected, community=None):
    source = folder / 'sample.safetensors'
    header, payload = {}, bytearray()
    for key, width in dims.items():
        start = len(payload)
        payload.extend(struct.pack('<f', 0.125) * (2 * width))
        header[key] = dict(dtype='F32', shape=[2, width], data_offsets=[start, len(payload)])
    data = json.dumps(header).encode()
    data += b' ' * (-len(data) % 8)
    source.write_bytes(struct.pack('<Q', len(data)) + data + payload)
    request = dict(directory=folder.as_uri(), source=source.as_uri(), keyword=word, name='Character Turner v2' if community else 'Synthetic',
                   communityFile=community)
    before = {p.name: p.read_bytes() for p in folder.iterdir()}
    result = subprocess.run([sys.argv[1], '--workspace-embedding'], input=json.dumps(request),
                            capture_output=True, text=True, timeout=30)
    assert result.returncode == (0 if expected else 1), (word, result.stdout, result.stderr[:200])
    if expected:
        entries = json.loads((folder / 'custom_textual_inversions.json').read_bytes())
        entry = entries[-1]
        assert entry['version'] == expected and entry['length'] == 2 and entry['keyword'] == word
        assert (folder / entry['file']).stat().st_size > 0 and '<' + word + '>' in result.stdout
        assert entries[0]['extra'] == 42
    else:
        assert before == {p.name: p.read_bytes() for p in folder.iterdir()}
    print(word, expected or 'rejected without changes')


with tempfile.TemporaryDirectory() as path:
    root = Path(path)
    registry = root / 'custom_textual_inversions.json'
    registry.write_text('[{"name":"Other","extra":42,"file":"old.ckpt","length":1,"version":"v1","keyword":"old"}]')
    exercise(root, {'*': 768}, 'sample1', 'v1')
    exercise(root, {'*': 1024}, 'sample2', 'v2')
    exercise(root, {'clip_l': 768, 'clip_g': 1280}, 'samplexl', 'sdxl_base_v0.9')
    exercise(root, {'*': 768}, 'sample1', None)
    exercise(root, {'*': 768}, 'two words', None)
    exercise(root, {'*': 20}, 'wrongshape', None)
    exercise(root, {'*': 768}, 'charturnerv2', None, 'charturner_v2_ti_f16.ckpt')
    registry.write_text('broken')
    exercise(root, {'*': 768}, 'catalog', None)
