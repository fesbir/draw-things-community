"""Offline Spanish reference speech for Video Workspace. JSON request on stdin."""
import json
import os
import sys
import time
from pathlib import Path

start = time.perf_counter()
os.umask(0o077)
os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  HF_HUB_DISABLE_TELEMETRY="1", TOKENIZERS_PARALLELISM="false")


def run():
    request = json.load(sys.stdin)
    text = " ".join(request["text"].split())
    transcript = request["transcript"].strip()
    reference = Path(request["reference"])
    model_path = Path(request["model"])
    output = Path(request["folder"])
    if not text or len(text.split()) > 45 or not transcript:
        raise ValueError("Introduce la transcripción y una frase de hasta 45 palabras.")
    if not reference.is_file() or not (model_path / "model.safetensors").is_file():
        raise ValueError("Falta la referencia WAV o el modelo local.")
    if json.loads((model_path / "config.json").read_text()).get("tts_model_type") != "base":
        raise ValueError("Se necesita Qwen3-TTS Base con soporte de referencia.")
    import mlx.core as mx
    import numpy as np
    import soundfile as sf
    from mlx_audio.tts.utils import load_model
    info = sf.info(str(reference))
    if info.format not in ("WAV", "WAVEX") or not 1 <= info.duration <= 30:
        raise ValueError("Elige una referencia WAV de 1 a 30 segundos.")
    loaded = time.perf_counter()
    model = load_model(str(model_path))
    if not model.tokenizer or not model.speech_tokenizer or not model.speech_tokenizer.has_encoder:
        raise RuntimeError("Falta el tokenizador de texto o el codificador de voz.")
    mx.eval(model.parameters())
    mx.synchronize()
    ready = time.perf_counter()
    seed = int(request["seed"])
    mx.random.seed(seed)
    samples = []
    for result in model.generate(text=text, ref_audio=str(reference), ref_text=transcript,
                                 lang_code="spanish", temperature=0.75, top_p=0.95,
                                 top_k=50, max_tokens=220 if len(text.split()) <= 24 else 360):
        samples.append(np.asarray(result.audio.astype(mx.float32)).reshape(-1))
    audio = np.concatenate(samples)
    mx.synchronize()
    rendered = time.perf_counter()
    if not np.isfinite(audio).all() or not audio.size or np.max(np.abs(audio)) < 0.001:
        raise RuntimeError("La síntesis no produjo audio válido.")
    rate = int(model.sample_rate)
    sf.write(output / "voz.wav", audio, rate, subtype="PCM_24")
    stats = dict(seed=seed, sampleRate=rate, duration=len(audio)/rate,
                 setup=loaded-start, load=ready-loaded, synthesis=rendered-ready,
                 total=time.perf_counter()-start, peakGB=mx.get_peak_memory()/1e9)
    (output / "metrics.json").write_text(json.dumps(stats, indent=2))


if __name__ == "__main__":
    run()
