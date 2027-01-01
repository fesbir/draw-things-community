# Voz local en Apple Silicon

Panel SwiftUI en Voz → Sintetizar con Qwen3-TTS y en Referencias. La app ejecuta un proceso aislado por toma, sin servidor de red. La transcripción y la frase viajan por entrada estándar. Solo usa un entorno de confianza configurado al empaquetar, nunca un ejecutable elegido por un flujo importado.

## Preparación de desarrollo

Usa un directorio privado fuera del repositorio como VOICE_RUNTIME. Instala Python 3.12 arm64, crea el entorno y coloca el modelo completo en la ruta indicada. El ejemplo usa uv y la revisión probada de MLX Community.

```sh
uv venv --python 3.12 "$VOICE_RUNTIME/env"
uv pip install --python "$VOICE_RUNTIME/env/bin/python" -r Apps/VoiceMLX/requirements.txt
"$VOICE_RUNTIME/env/bin/hf" download mlx-community/Qwen3-TTS-12Hz-1.7B-Base-bf16 --revision a6eb4f68e4b056f1215157bb696209bc82a6db48 --local-dir "$VOICE_RUNTIME/Qwen3-TTS-12Hz-1.7B-Base-bf16"
```

Antes de firmar el paquete nativo, añade el ejecutor y registra la ruta absoluta del entorno en Info.plist. Si se mueve el entorno es necesario actualizar la ruta y volver a firmar.

```sh
cp Apps/VoiceMLX/synthesize.py "$APP/Contents/Resources/synthesize.py"
plutil -replace LocalVoiceRuntime -string "$VOICE_RUNTIME" "$APP/Contents/Info.plist"
```

## Uso y límites

Elige una muestra autorizada WAV de 1–30 segundos. Un archivo de texto UTF-8 con el mismo nombre base permite rellenar la transcripción. Comprueba su contenido antes de sintetizar. Elige una frase en español de hasta 45 palabras. La duración es natural. El proceso usa temperatura 0,75, top-p 0,95, top-k 50 y 220 o 360 tokens. MLX Audio 0.6.13 aplica una penalización de repetición mínima de 1,5 en el modo de referencia con transcripción.

Cada toma conserva voz.wav de 24 bits, metrics.json y motor.log en Música/VideoWorkspace/Voces, en una carpeta nueva protegida. Abrir toma recupera el WAV con sus métricas. Usar como pista asigna el WAV y activa el montaje de audio si hay un flujo de vídeo. Para usar la voz en inferencia, selecciona Imagen + audio en un modelo compatible. El panel de voz no inicia vídeo.

El total interno incluye importación, carga, síntesis y escritura, sin el arranque externo de Python. La memoria indicada corresponde al pico de MLX. No sumarla a RSS. Mantén muestras, transcripciones, pesos y registros fuera de Git.
