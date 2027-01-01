# Video Workspace · macOS

Panel experimental en SwiftUI para el motor público de Draw Things. Enlaza DrawThingsCLILib en el mismo proceso y usa sus eventos y su cancelación. El código del panel se escribió desde cero. No incluye el binario de la aplicación comercial, modelos ni medios personales.

## Compilación desde la raíz del repositorio

Con las herramientas de Apple y un SDK de macOS compatible, ejecutar

```sh
swift build -c release --product gRPCServerCLI
swift build -c release --product VideoWorkspace
swift run -c release VideoWorkspace
```

El primer build necesita Internet para resolver paquetes. La generación solicita --local, --offline y --no-download-missing. Selecciona una carpeta con el modelo y sus componentes. Para el perfil de 56 cuadros utiliza H3 Ref2VA con su VAE, codificador y Turbo LoRA. Usa la opción Guardar para conservar la configuración y las rutas locales a las referencias. Moverlas invalida esas rutas. No publiques flujos, registros o resultados que contengan información privada.

## Flujos

- Imagen + audio usa la voz como referencia de inferencia. Para mantener el primer cuadro, usa una foto con la relación de aspecto del perfil. Con otra proporción, el motor puede usarla como referencia de estilo.
- Imagen + video usa el clip como referencia de movimiento y las imágenes en el tablero de referencias. Requiere fuerza 1. El audio opcional solo sustituye la pista al exportar. La combinación de ambas referencias temporales requiere el modo conjunto experimental.
- La pista original se limita a la duración del video. Si es corta, queda silencio al final. La toma base permanece aunque falle la mezcla. El montaje con AVFoundation puede recodificar la imagen.
- El inicio es un lienzo de 512 × 512 sin modelo. El Perfil I configura 56 cuadros y 8 pasos. Los resultados se guardan en Películas/VideoWorkspace, en una carpeta única por ejecución.

## Verificación sin descargar modelos

```sh
swiftc Apps/DrawThingsCLI/SamplingTimeline.swift Apps/WorkspaceTelemetry/ServiceMetrics.swift Apps/VideoWorkspace/{Workflow,PoseGuide,ColorGrid,ReferenceSupport,AnalysisDraft,ReferenceMedia,ImageSize,ImageRequest,Presets,PromptTools,Performance,RunMetrics,Layers,PanelLayout,TrainingLayers,TrainingDataset,GenerationQueue,History,ProjectArchive,ModelFiles}.swift Apps/VideoWorkspaceTests/Checks.swift -o /tmp/VideoWorkspaceChecks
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

## Historial y capas

Dibujar en un lienzo nuevo, abrir Capas y reducir la opacidad de Trazos. Ocultarlos debe desactivar la exportación si no queda contenido visible. Volver una revisión debe restaurar la opacidad anterior. Abrir Compartir con un trazo sintético y cancelar sin elegir ningún destino. Los controles de visibilidad se validan también en Checks.swift mediante píxeles de PNG y bytes de máscara.

Con un proyecto vacío, abrir Historial de Versiones y verificar una miniatura y cero ediciones. Dibujar, abrir el origen y avanzar con Siguiente. Volver al origen y dibujar algo distinto. Ediciones anteriores debe contener los dos trazos independientes y el origen. Más reciente debe mostrar el segundo trazo y el origen. Imagen generada debe seguir vacío. Abrir Árbol de versiones desde Herramientas para comparar ambas ramas.

Proyectos muestra la edición más reciente de cada proyecto y, por separado, los flujos guardados de forma explícita. El historial ofrece orden cronológico, árbol y resultados. Al abrir una versión y editarla se crea una rama que conserva los otros descendientes. En Lienzo se puede arrastrar el deslizador inferior para recuperar versiones. El menú contextual de cada fila permite crear otro proyecto desde esa versión.

Cada versión nueva es un archivo JSON comprimido con LZFSE y escritura atómica dentro de Application Support, organizado por proyecto. Se siguen leyendo las versiones de preferencias de la versión 0.4, sin inventar vínculos anteriores. El historial contiene descripciones y rutas locales. No incluye copias de los originales. No se purga automáticamente. En proyectos grandes, la acumulación de trazos puede aumentar tanto el espacio en disco como el tiempo de inicio.

En Capas, abre Transformar para mover, girar, escalar, duplicar o reordenar una imagen superpuesta. Los desplazamientos se guardan como fracciones de las dimensiones del lienzo. Las transformaciones también se aplican a la composición enviada al motor.

## Biblioteca de modelos

El selector rápido busca nombres, archivos, arquitecturas y modos de entrada. Administrar abre la biblioteca, con filtros para modelos de imagen, video, LoRA y Control. Despliega una fila para comprobar los archivos de la carpeta y localizarlos en Finder. Un archivo regular legible con tamaño positivo cuenta como presente. Esto no demuestra integridad ni compatibilidad de pesos. Las opciones del generador pueden requerir componentes adicionales.

La descarga es una acción explícita que se confirma por separado. Usa el descargador del motor con progreso por archivo y cancelación. Se limita al catálogo integrado y contrasta su lista de componentes para evitar solicitar nombres de adaptadores privados. Los modelos de la comunidad presentes en caché pueden seleccionarse si se instalan localmente. Generar sigue utilizando el modo local sin descarga automática.

Importar modelo admite un checkpoint local, nombre, palabra de activación, resolución de entrenamiento, codificadores y VAE. El análisis previo utiliza el modo de inspección del importador. La conversión requiere confirmación, escribe en la carpeta elegida y actualiza su catálogo personalizado. Usa únicamente archivos de confianza. Este proceso local independiente utiliza el ejecutable de la app para mantener libre el hilo de la ventana. No se solicita reemplazo de pesos ni descarga de dependencias. Se probaron la construcción de argumentos y la ruta de error de un archivo ausente. Queda por validar la conversión completa con pesos reales y la transferencia de un modelo.

## Análisis de imágenes

En Herramientas, Interrogar usa Qwen 3.5 4B con la [configuración de embeddings compartidos del modelo](https://huggingface.co/Qwen/Qwen3.5-4B/blob/main/config.json). La respuesta se puede editar antes de aplicarla al texto positivo. El interruptor CLIP solicita una primera evaluación y permite recalcular manualmente. Se emplean hasta 77 tokens del texto positivo y la similitud coseno multiplicada por 100, limitada a 0–100. Esta convención aún requiere comparación con la aplicación de referencia.

La entrada es una composición de las capas visibles con los trazos, o un resultado PNG visible. El análisis se ejecuta en un proceso local que recibe las rutas y el texto por una tubería. Requiere pesos oficiales íntegros. El proceso comprueba SHA-256 en cada ejecución, lo que añade tiempo de lectura. La descarga solo comienza tras confirmación. Para comprobar el rechazo de pesos dañados sin descargar ni ejecutar inferencia, usa `python3 Apps/VideoWorkspaceTests/AnalysisChecks.py RUTA_AL_EJECUTABLE`.

## Archivos y posición del lienzo

El desplegable junto a la carpeta permite reemplazar la base, añadir una capa o importar una máscara. Se guarda la ruta del archivo local. Para Fotos y portapapeles se conserva una copia TIFF local. Las máscaras se ajustan a todo el lienzo. El blanco permite regenerar, el negro y la transparencia protegen. El umbral es 128 en escala de grises. Solo se usan en modo de imagen fija. La goma de máscara también actúa sobre la máscara importada.

El menú de zoom copia la escala relativa, el ajuste y el desplazamiento en fracciones del lienzo mediante un tipo privado del portapapeles. Guardar región visible recorta la intersección con la ventana de dibujo a la resolución de la composición, sin incluir la cuadrícula ni los controles. El PNG puede conservar la transparencia.

El paquete macOS debe incluir la clave siguiente en Contents/Info.plist antes de la firma para permitir la acción explícita de guardar en Fotos. La aplicación solicita acceso solo para añadir imágenes. La selección usa el selector de Fotos del sistema.

```xml
<key>NSPhotoLibraryAddUsageDescription</key>
<string>Guardar en Fotos la composición o la región visible que elijas.</string>
```

## Proyectos locales

Proyectos reúne la edición actual, el último estado de cada historial y los flujos sin historial. Flujos conserva las configuraciones guardadas explícitamente. El menú de cada fila permite renombrar, duplicar, exportar y enviar a la papelera de la aplicación. Restaurar vuelve a mostrar el proyecto y su flujo. La papelera conserva el historial y los medios en disco. Si falta una entrada, abre el proyecto y selecciona su nombre de archivo en Referencias ausentes. La nueva ruta se aplica a la edición actual y conserva capas y trazos.

Exportar crea una carpeta .vwproject dentro del destino elegido. El formato propio contiene Project.json y copias de los medios, incluidos los resultados, las capas ocultas y las entradas de referencias. También incluye textos, nombres y parámetros. Revisa su contenido antes de compartirlo. La exportación completa incluye versiones anteriores y requiere que estén disponibles sus archivos. Para limitar los datos a la edición seleccionada usa Exportar solo esta versión. Los pesos de modelos se excluyen.

Importar copia los medios a la biblioteca local, conserva las relaciones entre versiones y asigna nuevos identificadores al proyecto y su historial. Utiliza la carpeta de modelos actual. Solo admite archivos multimedia regulares sin enlaces simbólicos y un manifiesto de hasta 128 MiB. Usa proyectos de confianza. Las pruebas sintéticas comprueban la separación entre proyectos, el recorrido de ida y vuelta, la deduplicación de archivos, el rechazo de rutas externas y la conservación de máscaras.

## Salida y memoria

En Avanzado o Todos, Amplificador utiliza el catálogo UpscalerZoo. El tamaño final es una estimación según el factor nativo o el elegido. RestoreFormer requiere también ParseNet. Seleccionar un componente oficial ausente muestra una confirmación y requiere volver a elegirlo tras la instalación. Se comprobó la cancelación sin instalar pesos. El motor decide si aplica cada operación según el modelo y el tipo de salida.

Conservar original después de reparación se aplica a imágenes fijas. La expansión puede ser negativa para reducir la zona de transición. Las tarjetas de mosaicos permiten usar los valores del modelo o fijar por separado ancho, alto y solapamiento para la difusión y la decodificación. Los tamaños se envían en píxeles, en múltiplos de 64. El ajuste de mosaicos no implica una mejora medida del rendimiento.

Guardar medios generados en es una preferencia local de la aplicación. Cuando se elige una carpeta, se conserva la toma de trabajo y se copia el PNG o MP4 final con un identificador único. La carpeta adicional no recibe los registros, el flujo ni la tabla de medidas. Esta preferencia no viaja en los proyectos.

## Editor y lotes

El tirador superior ajusta la altura del editor. Un doble clic restablece la altura. Ocultar el campo negativo conserva su contenido. El historial de texto agrupa las ediciones tras 400 ms de pausa y mantiene hasta 100 pares de descripciones durante la sesión de edición. Opciones de texto permite guardar el par en el historial del proyecto. En Herramientas de lienzo las flechas y el deslizador recorren las versiones del proyecto.

El selector de estilos ofrece ocho plantillas propias y permite guardar otras en las preferencias locales. El marcador {prompt} inserta el contenido previo del campo correspondiente. Sin marcador se reemplaza el campo. Los estilos pueden contener información privada. No se incluyen en el repositorio ni se exportan como biblioteca con un proyecto.

La cantidad de tomas se guarda en el flujo y admite de 1 a 32. Al solicitar varias se pide confirmación. La vista previa muestra todas las semillas antes de generar. Los nuevos flujos utilizan por defecto una sucesión seudoaleatoria reproducible con la función xorshift usada por Scale Alike. Se puede elegir una semilla fija o incrementar en uno, volviendo a cero tras 4294967295. Los flujos antiguos sin selección mantienen el incremento, ahora sobre 32 bits. Esta política de lote es independiente del modo de ruido de cada toma, que se puede delegar en el modelo o fijar en Legacy, Torch CPU, Scale Alike o NVIDIA GPU. Se procesa una toma por vez y se guardan sus mediciones y resultado por separado. Un fallo o una cancelación detiene el lote. Las tomas individuales no heredan la cantidad del lote. La prueba automática cubre el plan de semillas, los límites y la cancelación del plan, sin inferencia.

Para comprobar registros existentes, pasa una o varias carpetas con medidas.csv como argumentos de VideoWorkspaceChecks. El lector admite los formatos anterior y actual. Puede completar los tiempos con motor.log y etapas.csv. Mantén los registros y los resultados de pruebas personales fuera del repositorio.

### Inversiones textuales

Ejecuta `python3 Apps/VideoWorkspaceTests/EmbeddingChecks.py /ruta/al/ejecutable/VideoWorkspace`. La prueba usa SafeTensors sintéticos en carpetas temporales y valida tres arquitecturas, palabras clave, conservación del registro, archivos incompatibles y rechazo de huellas falsas. No descarga pesos ni inicia inferencias.

## Configuraciones locales y comunitarias

El botón de actualización del menú solicita únicamente el índice público de Draw Things. Para incluir una copia sin conexión, copiar el índice a `Contents/Resources/CommunityConfigs.json` del paquete antes de firmarlo. El índice y las configuraciones personales no se versionan en el repositorio.

Para comprobar la importación de todas las fichas y los argumentos de Ref2VA sin cargar pesos ni generar contenido, usar el ejecutable de pruebas compilado anteriormente.

```sh
curl -fsS https://models.drawthings.ai/configs.json -o /tmp/VideoWorkspaceConfigs.json
CONFIG_INDEX=/tmp/VideoWorkspaceConfigs.json /tmp/VideoWorkspaceChecks
```

Las pruebas de intercambio de ajustes usan archivos sintéticos y no acceden al portapapeles del sistema. Comprueban la entrada directa de JSON del motor y la lista de ConfigurationZoo, el modo de referencias, los parámetros de Control y LoRA, la exclusión de medios y descripciones y el rechazo de valores incompatibles. Para comparar la configuración manualmente, usar Configuraciones → … → Exportar JSON e Importar JSON. Revisar los campos omitidos antes de aplicar. No hace falta iniciar una generación.

## Encuadre y selección por color

En un lienzo vacío se muestran las herramientas. El botón de texto permite pasar al editor de descripciones. Los accesos junto a Auto ajustan al ancho o rellenan la vista. El menú de porcentaje también permite cambiar el zoom y transferir la posición entre ventanas compatibles.

Con una referencia o un trazo visible, pulsa la varita y elige un punto del lienzo. El control de tolerancia compara cada canal con el píxel inicial y solo conecta vecinos horizontales y verticales. Los píxeles completamente transparentes quedan separados de los visibles. La selección se recalcula en segundo plano. Crear capa guarda el recorte a tamaño de lienzo con el resto transparente. Para imágenes fijas también se puede crear o reemplazar una máscara, conservando la versión anterior en el historial. Cancelar descarta la selección. El menú contextual de la goma permite limpiar las referencias del lienzo.

## Selector y valores decimales

Abrir un lienzo nuevo al iniciar la app. Comprobar que Desactivado y 512 × 512 aparecen sin avisos de archivos faltantes. Dibujar y editar Fuerza con 62,5% seguido de Tabulador y 38.2 seguido de Retorno. El deslizador debe reflejar 0,625 y 0,382. Si está instalado el modelo compatible, elegir Perfil I desde el selector. Comprobar el peso 0,0625, desactivar el modelo y volver una revisión. No pulsar Generar. La prueba automática valida la persistencia sin modelo, el perfil y el cambio de arquitectura sin invocar el motor.

## Servidor local gRPC

Para empaquetar la aplicación, incluir gRPCServerCLI al lado de VideoWorkspace dentro de Contents/MacOS. Firmar el auxiliar antes de firmar el paquete. Para comprobar el ejecutable compilado en SwiftPM, ejecutar

```sh
python3 Apps/VideoWorkspaceTests/ServerChecks.py .build/release/gRPCServerCLI
```

La prueba inicia el servicio con una carpeta temporal vacía, comprueba el Echo autenticado y verifica el cierre del puerto cuando se corta la entrada del proceso. No solicita inferencias.

El servicio se inicia manualmente en Avanzado o Todos. Seleccionar un puerto disponible entre 1024 y 65535 y activar Habilitar. El servidor escucha en 127.0.0.1 con TLS. Usar un cliente compatible con los certificados de Draw Things y configurar su secreto compartido con Copiar clave de sesión. La clave cambia en cada inicio. Los clientes autorizados pueden solicitar inferencias al motor. El proceso utiliza la carpeta de modelos del momento de la conexión. No se anuncian servicios por Bonjour y la carga de archivos del cliente está desactivada. Para volver a generar desde el panel, detener el servidor con el interruptor o el botón de parada de la barra flotante. No dejarlo activo si no se utiliza.

## Servidor local HTTP

Seleccionar HTTP en Avanzado o Todos antes de habilitar el servidor. El puerto propuesto es 7860. Solo se escucha en 127.0.0.1. Las solicitudes requieren la cabecera Authorization con el esquema Bearer y la clave temporal de la tarjeta. Enviar JSON y cerrar la conexión tras cada respuesta. La prueba local, con el servidor de la carpeta de compilación y un catálogo vacío, se ejecuta con

```sh
python3 Apps/VideoWorkspaceTests/ServerChecks.py .build/release/VideoWorkspace --http
```

- GET / y GET /sdapi/v1/options devuelven las dimensiones, los pasos, los modelos de imagen disponibles con sus componentes y los ajustes de muestreo definidos al iniciar el servicio. No se incluyen las descripciones ni los archivos del proyecto.
- POST /sdapi/v1/txt2img necesita prompt y un modelo de imagen instalado identificado por model, salvo que se seleccionara uno al iniciar el servidor.
- POST /sdapi/v1/img2img necesita además una imagen en init_images, codificada en base64 con las mismas dimensiones que la solicitud. Admite strength o denoising_strength.
- Parámetros opcionales comunes incluyen negative_prompt, width, height, steps, seed, cfg_scale o guidance_scale, sampler_name o sampler_index, clip_skip, shift y restore_faces. Las dimensiones son múltiplos de 64 entre 128 y 4096. El cuerpo se limita a 32 MiB. Se procesa una imagen por solicitud, de una en una. El resultado se entrega en images como PNG en base64.
- Este subconjunto no admite lotes, máscaras, LoRA ni controles por HTTP. Los clientes deben enviar su propia referencia. La API no recupera el lienzo abierto ni añade resultados al historial. Para aplicar un cambio en los ajustes iniciales hay que reiniciar el servicio.

El monitor del panel derecho separa los contadores de la app y del proceso auxiliar. Metal, huella y RSS pueden solaparse. Los intervalos miden avisos consecutivos de una misma pasada. Las pruebas sin inferencia comprueban el transporte y el estado en reposo. Los argumentos y el reloj se comprueban en Checks.swift con entradas sintéticas.

## Scripts de Video Workspace

En Scripts, abre el ejemplo o importa un archivo JavaScript UTF-8. Evaluar muestra una consola y hasta 32 propuestas. Aplicar al flujo registra la propuesta seleccionada en el historial. El código siguiente modifica la semilla sin generar contenido.

```js
const config = pipeline.configuration
config.seed = (config.seed + 1) >>> 0
console.log(pipeline.prompts)
pipeline.run({configuration: config})
```

Los campos editables son width, height, steps, seed, numFrames, strength, guidanceScale, shift y sampler. Los argumentos prompt y negativePrompt de pipeline.run cambian las descripciones. Se conserva el modelo seleccionado. El proceso usa JavaScriptCore sin funciones de archivos, red o generación. Tiene límites de CPU, tiempo y supervisión del consumo de memoria. Revisa cualquier código de terceros antes de evaluarlo.

Actualizar catálogo obtiene scripts.txt y las fichas de [community-scripts](https://github.com/drawthingsai/community-scripts) y las conserva en las preferencias. La copia opcional de arranque en Contents/Resources/CommunityScripts.json es una lista de metadatos con folder, file, name, author y description. El código se solicita únicamente al elegir Descargar para revisar.

Para probar la interfaz de JavaScript sin inferencia, ejecuta desde la raíz del repositorio el siguiente comando tras compilar.

```sh
python3 Apps/VideoWorkspaceTests/ScriptChecks.py "$(swift build --show-bin-path)/VideoWorkspace"
```

## Medición de intervalos

Rendimiento → Comparar admite directorios con medidas.csv y opcionalmente etapas.csv o motor.log. Los intervalos se calculan entre avisos consecutivos de la misma pasada. Los registros antiguos requieren etiquetas Sampling numeradas y una marca Finishing con tiempo. La media y la mediana originales se conservan para detectar diferencias de metodología.

Exportar intervalos crea un CSV numérico por orden de toma. En la columna source, events indica eventos de la aplicación y log indica reconstrucción. La presión se cuenta por muestras. La GPU y el aumento de swap sobre la primera lectura son globales. La huella corresponde al proceso. No se suman huella, RSS y Metal.

Para verificar registros locales sin generar contenido, se pueden pasar los directorios como argumentos a VideoWorkspaceChecks y establecer INTERVAL_REPORT con la ruta de salida del CSV. El informe es local y no debe incluirse en el repositorio.

## Importar desde URL

En Modelos → Importar modelo → Descargar desde URL, usa un enlace HTTPS directo a un SafeTensors público. La descarga puede ocupar varios GB. Si dispones del SHA-256 publicado por el autor, introdúcelo antes de descargar. El archivo original se conserva en el destino seleccionado. Comprueba la huella y el origen antes de analizar. El botón Importar modelo personalizado solo se habilita tras un análisis correcto. No se admite reemplazar pesos existentes.

La prueba ModelTransferChecks usa URLProtocol con respuestas en memoria y datos sintéticos. El argumento opcional apunta al ejecutable compilado y activa la comprobación del análisis de arquitectura sin conversión.

    swiftc Apps/VideoWorkspace/{ModelFiles,ModelTransfer}.swift Apps/VideoWorkspaceTests/ModelTransferChecks.swift -o /tmp/ModelTransferChecks
    /tmp/ModelTransferChecks "$(swift build --show-bin-path)/VideoWorkspace"

## Recursos del intérprete de imagen

Para habilitar BLIP2 y Moondream, prepara los tres archivos de tokenización en el paquete antes de firmar. La aplicación los lee sin conexión. El script solo solicita vocabularios y reglas de combinación con revisiones y huellas fijas de [OPT](https://huggingface.co/facebook/opt-2.7b/tree/905a4b602cda5c501f1b3a2650a4152680238254) y [Moondream](https://huggingface.co/vikhyatk/moondream2/tree/af5f98991c2661d0c4448ff6c2fb3c19e74f1c02). No incluye pesos ni sustituye recursos existentes con otra huella. Comprueba las condiciones de cada recurso antes de redistribuir el paquete.

    python3 Apps/VideoWorkspaceTests/CaptionResources.py "Video Workspace.app/Contents/Resources/CaptionTokens"
    python3 Apps/VideoWorkspaceTests/AnalysisChecks.py "Video Workspace.app/Contents/MacOS/VideoWorkspace"

El codificador BLIP2 del fork requiere dimensiones de 364 × 364. Se usan las medias y desviaciones de [BLIP2](https://huggingface.co/Salesforce/blip2-opt-2.7b/raw/main/preprocessor_config.json). Moondream utiliza su propio preprocesador, con parches para la versión 20240520. Las pruebas contra el paquete ejercitan estos preprocesadores y la carga del vocabulario. La ruta de comprobación se detiene antes de la inferencia.

## PEFT y entrenamiento LoRA

Abre PEFT desde la barra lateral. Modelos LoRA permite revisar los adaptadores instalados y descargar los oficiales con confirmación. Importar utiliza ModelOp en un proceso separado. Puedes seleccionar un archivo local de confianza, descargar un SafeTensors por HTTPS o indicar la versión cuando la detección automática no sea suficiente. Los archivos se guardan con un identificador nuevo. Si la carpeta está compartida con otras aplicaciones, también podrán ver los adaptadores añadidos.

En Entrenamiento, selecciona un modelo base compatible y una carpeta con imágenes. Las descripciones son archivos de texto UTF-8 con el mismo nombre base. No se leen subcarpetas ni archivos ocultos. Guardar conserva los parámetros y la ruta local en las preferencias de la aplicación. Duplicar crea una copia editable. Restablecer vuelve a los valores iniciales sin borrar ajustes guardados.

Validar ejecuta train lora con --dry-run, --offline y --no-download-missing en un proceso independiente. Se pueden revisar conjuntos sin pesos instalados. Para entrenar se requieren todos los componentes y confirmación explícita. Un cambio en los datos o los parámetros requiere validar otra vez. La aplicación no descarga automáticamente los modelos que falten.

Crear permite elegir varias imágenes y una carpeta de destino. Se crea una subcarpeta con copias numeradas y descripciones independientes. Fijo utiliza el texto indicado para todas las copias. Automático lee el .txt de cada imagen y usa el texto indicado cuando falta la descripción. Abrir carpeta existente utiliza directamente los archivos y no los modifica.

Durante el entrenamiento puedes solicitar la cancelación en la tarjeta de validación. El entrenador escribe adaptadores con prefijo único en la carpeta de modelos y los registra en el catálogo LoRA. Para reanudar, elige un adaptador compatible cuyo nombre termine en _N_lora_f32.ckpt y establece un total de pasos mayor que N. La compatibilidad se filtra por arquitectura. El ajuste Guardar cada admite cero para guardar solo al final.

La prueba sintética no inicia entrenamiento ni requiere modelos.

    python3 Apps/VideoWorkspaceTests/AdapterChecks.py "Video Workspace.app/Contents/MacOS/VideoWorkspace"
    python3 Apps/VideoWorkspaceTests/TrainingChecks.py "Video Workspace.app/Contents/MacOS/VideoWorkspace"

La prueba incluye dos adaptadores que comparten un decodificador de transparencia sintético. Se comprueba que los conflictos de archivos, las dimensiones incompatibles, los enlaces simbólicos, un resumen oficial incorrecto y la ausencia de datos externos dejan intactos los archivos de destino. El ensayo usa metadatos de formas, sin inferencia.

## Resultados en el historial

Las copias locales de un proyecto o versión comparten el archivo de resultado. Para trasladar una copia con sus medios, exporta el proyecto. Si mueves un resultado, abre el menú de la versión y elige «Localizar resultado…». También aparece en Proyectos cuando la versión está activa. Selecciona el PNG o MP4 correspondiente. Se actualiza solo la ruta de esa versión. Las otras versiones que apuntaban al mismo archivo conservan sus rutas.

La variable opcional `WORKSPACE_TEST_EXISTING_MOVIE` permite comprobar la revinculación de un MP4 existente en memoria con el ejecutable de pruebas. La prueba solo lee el archivo.

## Cola de generación local

Con el flujo listo, usa «Añadir flujo actual» en Flujos o el menú contextual de generación. Cada lote apunta a una versión de proyecto y conserva las semillas planificadas. Los medios y modelos permanecen en sus rutas originales. El menú de cada lote permite cambiar el orden o quitarlo sin borrar las versiones. La confirmación incluye las cantidades de imágenes y videos.

Durante una cola, la pausa actúa al completar la toma actual. Cancelar solicita la parada del motor. Al reabrir, el procesamiento queda detenido hasta volver a confirmarlo. Si la aplicación se cerró antes de registrar un resultado, revisa los archivos de salida antes de repetir esa toma. La aplicación reconoce resultados registrados incluso si la cola aún no había actualizado su contador.

### Controles avanzados de PEFT

En Entrenamiento, elige el modelo base y una resolución independiente del lienzo. Para conservar las proporciones, activa la relación de aspecto y elige escalas adicionales. En Capas Entrenables puedes indicar bloques como `0-3, 6` o dejar el campo vacío para incluirlos todos. Los límites dependen de la arquitectura. Elige una carpeta para los eventos de TensorBoard si quieres registrar el progreso. La exportación EMA añade dos adaptadores al terminar. Comprueba primero la configuración sin entrenar mediante TrainingChecks.py.

### Descripciones para conjuntos de entrenamiento

En PEFT → Entrenamiento → Automático, selecciona Solo archivos .txt para reutilizar textos y aplicar una frase predeterminada donde falten. También puedes elegir un intérprete local. Si necesita componentes, confirma la descarga antes de crear el conjunto. Al pulsar Crear se copian las imágenes seleccionadas y se procesan en orden. El intérprete solo recibe las copias sin texto útil. Cancelar descarta el conjunto en preparación. Abrir carpeta existente nunca inicia análisis.

Pulsa una miniatura para revisar el texto. Solo puedes guardar correcciones en el último conjunto creado durante la sesión. Guardar invalida la validación anterior. Comprueba los textos antes de entrenar, ya que un intérprete puede inventar detalles.

### Encuadre del lienzo

En la ventana del lienzo, ⌘− reduce, ⌘+ amplía y ⌘0 vuelve al encuadre automático y centra el área de generación. El menú de visualización ofrece también Ajustar al ancho, Rellenar y copiar o pegar la ubicación. El selector del porcentaje mantiene los niveles fijos y los incrementos finos.

### Editor de prompts

El tirador superior ajusta la altura total. El divisor interior permite dedicar más espacio a una descripción. Un doble clic en cada tirador restaura su ajuste inicial. Las flechas y el deslizador recuperan las dos descripciones juntas. Desplaza la barra inferior horizontalmente para acceder a todos los controles. El menú de opciones también incluye abrir y pegar imágenes.

### Dibujo limitado a una selección

En Herramientas de lienzo, activa la varita y pulsa la región que quieras seleccionar. Ajusta Tolerancia y elige Pincel o Borrador. El ojo junto al recuento de píxeles oculta el resaltado sin liberar el trazo. Deseleccionar permite volver a pintar libremente. Los trazos anteriores conservan su propio recorte, también al exportar el proyecto. En modo de imagen puedes usar la misma región con las herramientas de pintura y borrado de máscara.

Los proyectos portátiles con recortes requieren un lector de formato 2, disponible desde la versión 0.41. Sin recortes se sigue exportando el formato 1.

### Proyectos SQLite de Draw Things

Ejecuta desde la raíz con el módulo Python de FlatBuffers, por ejemplo el incluido en el checkout de SwiftPM. Usa la ruta absoluta del ejecutable. La prueba construye los registros en una carpeta temporal, sin red ni inferencia.

```sh
PYTHONPATH=.build/checkouts/flatbuffers/python python3 Apps/VideoWorkspaceTests/NativeHistoryChecks.py "$(swift build --show-bin-path)/VideoWorkspace"
```

Comprueba selección de rama, rangos UTF-16, texto directo, configuración, LoRA, imagen y máscara NNC, identidad del origen, WAL y datos truncados.

Las pruebas de historial también comprueban la posición y escala de dos planos, la unión de máscaras y el orden de los cuadros de un clip. La prueba de audio usa dos impulsos numéricos en canales distintos, uno más allá del primer bloque del escritor. Se validan los datos WAV sin reproducción ni generación de video.

### Referencias audiovisuales

Para incluir videos existentes en las comprobaciones de lectura, define la variable de entorno `REFERENCE_TEST_FOLDER` al ejecutar VideoWorkspaceChecks. El directorio debe contener al menos un MP4 válido. Se lee el primer cuadro de cada MP4 junto con un WAV de prueba, sin iniciar inferencia ni escribir en el directorio de entrada.

## MiniMax H3 local

Ref2VA permite seleccionar vídeo desde texto sin referencias. En Rendimiento → En vivo → MiniMax H3, «Liberar entre etapas» viene activado y se guarda con el flujo. Desactívalo para recuperar la gestión anterior. El cambio se aplica a la siguiente toma local y queda registrado en la consola como `H3 phase memory: on` u `off`. Metal recomendado indica el tamaño de trabajo que sugiere el dispositivo.

Para una comparación controlada, mantén el mismo modelo, LoRA, referencias, texto, semilla, dimensiones, cuadros, pasos, guidance y muestreador. Separa preparación y decodificación del tiempo por paso. Registra también Metal, presión y variación del swap. Las pruebas de Checks.swift comparan los argumentos de ambos modos sin iniciar inferencia.

## Voz local 0.79

Ver [preparación del entorno MLX](../VoiceMLX/README.md). Verifica que el panel de Voz pueda abrir un WAV sin métricas y una toma con metrics.json. Con la transcripción o la frase vacía, la síntesis debe quedar deshabilitada. La generación de vídeo se controla por separado. Comprueba que un WAV inexistente produzca un error antes de cargar pesos.
