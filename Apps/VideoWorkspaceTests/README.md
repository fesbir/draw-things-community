# Video Workspace · macOS

Panel experimental en SwiftUI para el motor público de Draw Things. Enlaza DrawThingsCLILib en el mismo proceso y usa sus eventos y su cancelación. El código del panel se escribió desde cero. No incluye el binario de la aplicación comercial, modelos ni medios personales.

## Compilación desde la raíz del repositorio

Con las herramientas de Apple y un SDK de macOS compatible, ejecutar

```sh
swift build -c release --product VideoWorkspace
swift run -c release VideoWorkspace
```

El primer build necesita Internet para resolver paquetes. La generación solicita --local, --offline y --no-download-missing. Selecciona una carpeta con el modelo y sus componentes. Para el perfil de 56 cuadros utiliza H3 Ref2VA con su VAE, codificador y Turbo LoRA. Usa la opción Guardar para conservar la configuración y las rutas locales a las referencias. Moverlas invalida esas rutas. No publiques flujos, registros o resultados que contengan información privada.

## Flujos

- Imagen + audio usa la voz como referencia de inferencia. Para mantener el primer cuadro, usa una foto con la relación de aspecto del perfil. Con otra proporción, el motor puede usarla como referencia de estilo.
- Imagen + video usa el clip como referencia de movimiento y las imágenes en el tablero de referencias. Requiere fuerza 1. El audio opcional solo sustituye la pista al exportar. La combinación de ambas referencias temporales requiere el modo conjunto experimental.
- La pista original se limita a la duración del video. Si es corta, queda silencio al final. La toma base permanece aunque falle la mezcla. El montaje con AVFoundation puede recodificar la imagen.
- Ajustes iniciales de 56 cuadros y 8 pasos. Los resultados se guardan en Películas/VideoWorkspace, en una carpeta única por ejecución.

## Verificación sin descargar modelos

```sh
swiftc Apps/VideoWorkspace/{Workflow,Performance,Layers}.swift Apps/VideoWorkspaceTests/Checks.swift -o /tmp/VideoWorkspaceChecks
/tmp/VideoWorkspaceChecks
```

Este chequeo valida la construcción de argumentos y la persistencia con archivos ficticios. Toma una muestra del equipo. No demuestra que SwiftPM pueda enlazar el motor ni que se complete una inferencia. Para validar de extremo a extremo comprobar ambos modos con medios propios, confirmar el número de cuadros y la pista final, recuperar un flujo guardado y probar Cancelar.

## Mediciones

medidas.csv usa tiempos monotónicos y GB decimales. GPU es actividad global del controlador, no una atribución exclusiva a la app. Metal es currentAllocatedSize del dispositivo en el proceso. Huella y RSS abarcan la aplicación. Los indicadores se solapan. Si el sistema no publica una cifra se deja vacía. Se solicita cancelación cooperativa tras tres muestras seguidas de presión roja, huella superior a 40 GB o lecturas esenciales inválidas. No es un límite físico de memoria.

Para comparar perfiles mantén fijas las referencias, el texto, el adaptador, los pasos y la semilla. Compara primero 4 y 8 bits a 384 × 704. Después cambia solo la resolución a 768 × 1408 manteniendo 4 bits. Distingue arranque frío y caliente, repite al menos tres veces y compara medianas, incremento de swap frente a la primera muestra, presión y picos de Metal. Evalúa calidad y sincronía por separado.

El selector consulta el catálogo incluido y los metadatos locales en caché. Se puede cambiar de carpeta y seleccionar otro checkpoint sin descargar archivos. Las opciones de referencia dependen de la familia. Consulta [cobertura y límites experimentales](Parity.md).

## Pintura y edición regional

En Lienzo, el pincel dibuja en una capa de trazos independiente. La goma quita pintura sin tocar la foto. Los puntos se guardan en coordenadas normalizadas y el diámetro se expresa en píxeles de salida. Deshacer y rehacer operan sobre los trazos. El PNG compuesto excluye la superposición de máscara.

Con un modelo de imagen y una referencia aparecen los pinceles de máscara. El área marcada se envía al generador local como región de edición y el resto se marca para preservar. Las pruebas comprueban orientación y composición sin cargar pesos. El efecto final depende de la arquitectura y no se ha validado con inferencia. La máscara queda inactiva en modos de video.
