# Cobertura del panel de macOS

La interfaz se implementa con SwiftUI. Referencias de comportamiento en la [guía de interfaz](https://github.com/drawthingsai/community-docs/blob/main/Documentation.docc/1.UI.md) y en el código de generación del repositorio. Esta lista es provisional.

| Área | Implementado | Pendiente de validar o integrar |
| --- | --- | --- |
| Modelos | Catálogo local y en caché, búsqueda, carpeta, selección de checkpoints presentes | Descarga, importación, gestión de dependencias y perfiles por arquitectura |
| Lienzo | Foto, zoom, resultado y reproducción | Máscaras, capas, edición regional, historial visual y tablero con varias referencias |
| Generación | Texto positivo y negativo, semilla, tamaño, pasos, cuadros y opción Turbo para Ref2VA | Muestreadores, guía editable, LoRA múltiples, ControlNet y escalado |
| Flujos | Guardar, duplicar, recuperar rutas y parámetros | Editor por nodos, cola, lotes y automatización |
| Multimedia | Foto con voz, foto con movimiento, pista de salida opcional y modo conjunto experimental | Validar fidelidad, sincronía y límites de memoria de cada combinación con inferencia real |
| Rendimiento | GPU del sistema, Metal del proceso, huella, RSS, swap, presión y CSV | Perfil por etapa y comparaciones repetidas por modelo |

## Referencias simultáneas

La ruta experimental requiere selección explícita, ejecución local sin red, imagen, video y audio. Conserva la comprobación de Ref2VA, fuerza 1 y 22 cuadros como mínimo. La ruta habitual sigue rechazando video y audio simultáneos. No se modificaron pesos.

En DrawThingsCLI.swift, el clip ocupa el lienzo, la foto se incorpora al tablero y la onda de audio entra como pista de condicionamiento. LocalImageGenerator.swift construye las etiquetas de video, imagen y audio y codifica las referencias. El montaje opcional con AVFoundation sucede después. Para evaluar la capacidad real del modelo conviene desmarcar el montaje y comparar con ejecuciones de referencia sin clip y sin voz, manteniendo semilla, tamaño y pasos. No se ha verificado que la red aproveche las tres señales ni que mantenga sincronía labial.
