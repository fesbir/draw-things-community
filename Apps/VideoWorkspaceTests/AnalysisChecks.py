import json, subprocess, tempfile, sys
from pathlib import Path

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder)
    for file, prompt in [('qwen_3.5_4b_i8x.ckpt', None), ('clip_vit_l14_f16.ckpt', 'test')]:
        (root / file).write_bytes(b'invalid')
        request = dict(directory=root.as_uri(), image=(root / 'image.png').as_uri(), prompt=prompt)
        result = subprocess.run([sys.argv[1], '--workspace-analysis'], input=json.dumps(request),
                                capture_output=True, text=True, timeout=15)
        assert result.returncode == 1 and file in result.stdout and 'integridad' in result.stdout, result
        print('Rejected invalid', file)
