# Cobertura del panel de macOS

La interfaz se implementa con SwiftUI. Referencias de comportamiento en la [guía de interfaz](https://github.com/drawthingsai/community-docs/blob/main/Documentation.docc/1.UI.md) y en el código de generación del repositorio. Esta lista es provisional.

## Comparación con Draw Things 26.1123.0 en macOS

Se inspeccionaron la ventana y sus controles de accesibilidad con Computer Use. La aplicación de referencia tenía el modelo desactivado. Las opciones dependientes del modelo se contrastaron con el código del motor. No se ejecutó una inferencia en esta revisión.

| Área | Video Workspace 0.77 | Diferencias pendientes |
| --- | --- | --- |
| Distribución | Barra de 78 pt, inspector de 292 pt, herramientas de 236 pt, cuadrícula alineada al área de generación, panel inferior flotante y paneles plegables | Por debajo de 987 pt se prioriza el último panel solicitado y al ampliar se recuperan los paneles abiertos. Falta probar varias pantallas y comparar la transición en vivo |
| Tablero de referencias | Referencias ponderadas, selección de archivos, Fotos, pegar, soltar, ordenar y desactivar. Entrada local shuffle y lectura SQLite | Falta comparar el panel con un proyecto real y comprobar el efecto de cada familia |
| Clips del historial | Visor por cuadro, forma de onda, pista WAV compartida y navegación desde lista y galería | Falta contrastar reproducción y sincronía con clips reales |
| Proyectos SQLite | Lectura de Dflat y tensores NNC en una copia privada y exportación experimental de instantáneas, historiales con capas visibles y clips indexados con audio opcional | Faltan archivos exportados reales, apertura en Draw Things, edición nativa de ramas, verificación de máscaras superpuestas, calibración de coordenadas y sincronía audiovisual con clips reales |
| Navegación | Proyectos, Configuraciones, Scripts, PEFT, Flujos y Modelos | Faltan cuenta y parte de los servicios de red |
| Configuración | Básico, Avanzado y Todos, ayudas plegables, búsqueda comunitaria y local, duplicar, guardar como, copiar y pegar ajustes con vista previa, restablecer a lo recomendado | Intercambio de JSON del motor y listas de ConfigurationZoo. Falta verificar el tipo privado del portapapeles de Draw Things |
| Salida avanzada | Dos pasadas con resolución inicial y fuerza editables, seis amplificadores oficiales, catálogo local de escaladores, factor nativo o 2×/4×, RestoreFormer y ParseNet, conservación de píxeles fuera de máscara, desenfoque, expansión y copia automática del archivo final | Falta verificar el resultado con pesos reales por arquitectura, especialmente en video |
| Modelos | Selector rápido con estado Desactivado, componentes, tamaños, verificación SHA-256 manual, carpeta, filtros por familia y entradas, descarga con confirmación, descarga HTTPS de SafeTensors, análisis e importación local | Mezcla de modelos, verificación de archivos sin huella publicada y pruebas de descarga y conversión con modelos completos |
| LoRA | Etapas Auto, Base y Refinador, catálogo local y oficial, conversión, copia entre catálogos y papelera recuperable | Copia de decodificadores transparentes con comprobación estructural. Falta probar pesos reales y salida alfa por familia |
| Tamaño de Imagen | Resoluciones del motor, forma libre, carrusel de diez proporciones, tres escalas, ancho y alto editables | Calibrar escalas para cada familia y verificar límites del original |
| Parámetros | Ajustes de Stable Cascade, Kandinsky 2.1 y Stable Video Diffusion, 20 muestreadores según config.fbs, semilla, guía, fuerza, tamaños, LoRA y Control con buscador, filtros por arquitectura y pesos individuales, mosaicos independientes de difusión y decodificación | Se consultan los catálogos y se usa el nombre para adaptadores sin metadatos. Falta validar redes y preprocesadores por arquitectura. El motor valida la combinación de entradas antes de la inferencia local de Control |
| Lienzo | Arrastrar archivo, pegar imagen desde botón, zoom relativo al ajuste, desplazar, componer capas visibles con opacidad, posición, escala, giro y orden, exportar PNG, pintar, editar bocetos de Control, borrar, deshacer, rehacer, seleccionar regiones contiguas por color, restringir trazos a la selección y enmascarar imágenes | Validar profundidad y edición regional con inferencia |
| Archivos | Selector nativo de compartir y menús de Fotos, archivos y portapapeles para imagen, capa y máscara. Exportar la composición o recortar la región visible del lienzo en PNG | Sin validar la fototeca personal. Falta compartir con otras aplicaciones y contrastar el recorte en resultados de distinta proporción |
| Zoom | Pellizco anclado en macOS 14 o superior, ajustes por ancho, relleno y área, ocho incrementos finos, niveles del 50 al 400 % y copiar y pegar ubicación dentro de Video Workspace | No se ha verificado la interoperabilidad del portapapeles con Draw Things |
| Herramientas | Textos positivos por codificador, referencias, capas, métricas, miniaturas, árbol, filtro de resultados, galería de tres columnas y deslizador por rama. Editor de altura ajustable con descripciones positiva y negativa simultáneas, historial de texto, buscador de estilos en cuadrícula y lista, plantillas locales | Estilos propios. Faltan las categorías completas del original y verificar miniaturas de resultados de generación |
| Análisis local | Intérpretes Qwen 3.5 4B, BLIP2, Moondream 1 y dos variantes de Moondream 2, edición de la respuesta y cálculo manual con CLIP ViT-L/14, confirmación de descarga y comprobación SHA-256 | Moondream 1 ejecutado con pesos reales, con errores de descripción. Faltan los demás intérpretes y contrastar la escala numérica |
| Persistencia | Lista local, galería, papelera recuperable, flujos, versiones comprimidas, revinculación de referencias y carpetas .vwproject con medios y ramas de historial | Sin compatibilidad demostrada con el formato de Draw Things. Lotes secuenciales con semillas configurables sin validar con inferencia. Cola local persistente por versión y semilla. Falta la red local. Se puede localizar un resultado movido por versión |
| API local | gRPC con TLS, HTTP con opciones, txt2img e img2img, clave por sesión y cierre desde la barra | Inferencia con cliente externo sin verificar. HTTP admite una sola imagen, sin lotes, máscaras ni adaptadores |
| Rendimiento | Monitor en vivo, comparación local de registros, GPU global, Metal, memoria unificada total, no libre y comprimida, huella, RSS, swap, presión, intervalos por paso y exportación CSV | Falta medir el impacto de los mosaicos y contrastar las etapas con inferencia real |
| Multimedia | Imagen y voz, movimiento, pista de salida y modo conjunto experimental | Pendientes sincronía, calidad y rendimiento de inferencia |

La validación automática usa archivos sintéticos, comprueba argumentos y persistencia, y verifica píxeles de una composición de referencia. Las pruebas visuales incluyeron el catálogo local, las dependencias, la cancelación previa a la descarga, los filtros LoRA y Control, dos ramas de dibujo, recuperación tras reinicio, navegación con el deslizador, la vista principal, el catálogo, el perfil de 56 cuadros y la navegación entre paneles. También se comprobaron el cambio a 108,33 %, la ampliación del historial y la activación del menú de exportación después de dibujar. En una copia aislada se creó un proyecto vacío, se renombró, se envió a la papelera de la aplicación y se restauró con ambas versiones. La exportación e importación se verificaron con datos sintéticos. En Avanzado se contrastaron los seis amplificadores, las confirmaciones de descarga y el tamaño independiente de ambos mosaicos al pasar a Todos. Se verificó la aplicación de un estilo, deshacer y rehacer ambos textos y recorrer dos versiones del lienzo. La planificación de lotes se comprobó sin ejecutar el motor. No se midió una mejora de velocidad.

## Referencias simultáneas

La ruta experimental requiere selección explícita, ejecución local sin red, imagen, video y audio. Conserva la comprobación de Ref2VA, fuerza 1 y 22 cuadros como mínimo. La ruta habitual sigue rechazando video y audio simultáneos. No se modificaron pesos.

En DrawThingsCLI.swift, el clip ocupa el lienzo, la foto se incorpora al tablero y la onda de audio entra como pista de condicionamiento. LocalImageGenerator.swift construye las etiquetas de video, imagen y audio y codifica las referencias. El montaje opcional con AVFoundation sucede después. Para evaluar la capacidad real del modelo conviene desmarcar el montaje y comparar con ejecuciones de referencia sin clip y sin voz, manteniendo semilla, tamaño y pasos. No se ha verificado que la red aproveche las tres señales ni que mantenga sincronía labial.

## Rendimiento en 0.12

Se verificaron visualmente la actualización en vivo y la lectura de un registro anterior en Comparar. La memoria no libre incluye cachés. Un guion indica una medición ausente. El monitor conserva los máximos de la última ejecución por separado. Las pruebas sin inferencia cubren los cambios de pasada y los intervalos entre eventos consecutivos. Los tiempos del motor pueden diferir de estos intervalos.

## Integridad en 0.13

El escudo junto al tamaño de un componente permite verificarlo en segundo plano y cancelar la lectura. Si falta la huella local, se puede consultar el índice público models_sha256.json de Draw Things. La consulta descarga el índice completo sin comunicar el nombre del archivo. Se comprobó una coincidencia con un VAE instalado y se probaron los casos de diferencia y referencia ausente con archivos de prueba. El resultado se refiere al componente leído en ese momento.

## Selectores LoRA y Control en 0.14

Comparación con el selector LoRA de Draw Things en Básico. El panel integrado mide 290 pt de ancho y hasta 616 pt de alto. Incluye búsqueda, filtros Comp. y Todos, acceso al administrador, desactivación individual y grupos según el catálogo disponible. El botón + conserva los adaptadores existentes. El control de peso y el motor comparten la selección de Turbo. La entrada local de Turbo se reconoce por su nombre de archivo conocido si falta la ficha en el catálogo.

En la copia aislada se probó el foco automático de teclado, búsquedas de Turbo, SDXL y Canny, filtro, cierre con Escape, desactivación y reactivación de Turbo desde Administrar. El editor de prompts quedó vacío. Las pruebas de configuración cubren reemplazo, límites, independencia de Control y peso único de Turbo.

La lista del original mostraba dos adaptadores locales y entradas comunitarias que la carpeta y el catálogo del fork no ofrecían. Los colores se calculan por archivo. Comp. usa la arquitectura declarada y excluye archivos sin versión conocida. Esta comprobación no valida el efecto durante la inferencia. La tarjeta Control comparte el selector y queda pendiente comparar sus ajustes específicos por tipo de red.

## Inversiones textuales en 0.15

En Avanzado y Todos, T.I. Embedding abre un gestor de 478 × 524 pt. El catálogo incluido reúne 23 entradas y las huellas de los índices públicos [embeddings.json](https://models.drawthings.ai/embeddings.json) y [embeddings_sha256.json](https://models.drawthings.ai/embeddings_sha256.json). Las descargas requieren confirmación. Se admiten archivos locales y enlaces HTTPS de confianza de hasta 32 MiB. El importador separado valida la lectura de los vectores y el reconocimiento de la palabra clave antes de registrar el archivo. El generador local habilita las palabras clave compatibles para SD v1, v2 y SDXL Base.

Computer Use permitió comparar ambas pestañas y probar la importación local, persistencia, bloqueo por arquitectura y cancelación de descarga. Las pruebas sintéticas no acreditan resultados de inferencia. Pendientes las descargas completas, la actualización dinámica del índice, formatos PyTorch ZIP reales y el efecto del token con pesos de generación.

## Control en 0.16

Ajustes individuales de intervalo y prioridad, entrada para redes sin modificador fijo, promedio global para Shuffle, reducción para mosaicos y variantes afines con lienzo, y bloques de destino para IP-Adapter. Las redes con entrada personalizada comparten una imagen de Control independiente. La referencia se incluye en proyectos portátiles y se puede revincular. Con fuerza al 100 % y Control activo, se conserva la entrada del lienzo cuando no hay una imagen de Control independiente. Se comprueba la compatibilidad de cada red activa mediante ImageGeneratorUtils.canInjectControls antes de la inferencia local.

Draw Things con el modelo desactivado no mostró la tarjeta Control en Avanzado ni Todos. Se contrastaron los parámetros con config.fbs, JSControl y LocalImageGenerator. En la copia aislada se verificaron tres fichas sintéticas, campos condicionales, restablecimiento y selección y retirada de la referencia. La prueba de proyecto verifica los bytes de la imagen tras exportar y reabrir. Sigue pendiente el contraste visual con una red activa en el original y la inferencia con pesos reales.

## Recomendaciones y cuadros en 0.17

La tarjeta Modelo permite comparar ajustes con los que resuelve el motor local, incluidas las recomendaciones comunitarias que ya estén en caché. Muestra los parámetros aplicables antes de cambiarlos. La propuesta puede conservar Turbo a ocho pasos o desactivarlo para usar el valor del modelo. El acceso al perfil I usa específicamente el archivo Ref2VA de 4 bits. Las operaciones se registran en el historial. En Avanzado se puede modificar el desplazamiento del muestreo y su dependencia de la resolución.

Se comprobaron las dos rutas en la copia aislada mediante Computer Use, así como la restauración del perfil I y el incremento de 56 a 73 cuadros en H3. El selector aplica la secuencia de cuadros de H3 y LongCat según las validaciones de la CLI. La propuesta solo modifica los ajustes mostrados. No se ha validado la inferencia ni la equivalencia del panel de comparación con el original. El explorador de configuraciones completas continúa pendiente.

## Comprobación de configuraciones · 0.18

Con Computer Use, el menú de Draw Things y el de prueba mostraron en el mismo orden las tres coincidencias para «MiniMax» y ocultaron las acciones durante la búsqueda. El panel independiente del original se pudo leer por accesibilidad, pero su geometría exacta queda por contrastar. En la aplicación de prueba se aplicó Ref2VA de 8 bits a 832 × 512, 124 cuadros y 50 pasos. Se comprobó la nueva versión, la duplicación de ajustes, la vista de recomendaciones y el regreso al perfil I con Turbo. No se ejecutó ninguna inferencia.

El índice público de prueba contenía 68 entradas. La comprobación de lectura usa fichas sintéticas para los modelos ausentes. No acredita la ejecución de cada modelo. El menú solo aplica la variante exacta instalada. Las configuraciones con controles comunitarios no vacíos todavía no se importan.

## Dimensiones · 0.19

El desplegable de Draw Things y el del fork mostraron 44 resoluciones en el Mac de prueba. La aplicación consulta DeviceCapability.scales. Se contrastaron el orden de las proporciones, el marco seleccionado, el segmentado y los reguladores. La altura observada de la tarjeta fue de unos 315 puntos en ambas aplicaciones.

Se verificaron por Computer Use el cambio a 1:1, la escala Normal del modelo instalado, la entrada de 768 × 512, el rechazo de 385 píxeles, la cancelación sin cambios, el arrastre de ancho de 384 a 1920, el incremento accesible a 1984 y el retorno mediante clic a 768 × 1408. No se ejecutó inferencia.

Normal toma como referencia la escala predeterminada del modelo. Pequeña y Grande usan factores estimados de 0,75 y 1,5. Las dimensiones se ajustan a la cuadrícula de 64 píxeles, con prioridad para la proporción exacta cuando la desviación del lado equivalente no supera el 20 %. Esta regla es propia. No se cambiaron parámetros del proyecto original para medir el resultado de cada selección.

## Semilla y muestreo · 0.20

Con el modelo desactivado, el inspector Básico del original termina en el tamaño de imagen. Se revisaron también Avanzado y Todos sin activar un modelo. Las tarjetas adicionales del fork siguen el estilo general observado. Su orden y su geometría con un modelo activo no están verificados en la aplicación original. La acción de semilla sigue la [guía de la comunidad](https://github.com/drawthingsai/community-docs/blob/main/Documentation.docc/1.UI.md). El clic derecho abre un menú de edición y copia.

La prueba aislada verificó la sincronización entre inspector y panel flotante, el límite UInt32, la opción Scale Alike, las semillas previstas para dos tomas y el cambio de secuencia. Se seleccionó DDIM Trailing entre 20 algoritmos, se restauraron ocho pasos para Turbo y se ajustó la guía en una décima. Las pruebas de código comprueban argumentos del motor, no resultados generados. La sucesión derivada utiliza el algoritmo de Scale Alike de LocalImageGenerator, sin garantizar equivalencia con cada modalidad de lote de la aplicación comercial.

## Panel flotante, encuadre y varita · 0.21

En la primera apertura se propone una ventana de 1024 × 768 puntos. macOS puede restaurar un tamaño anterior. Con herramientas visibles, ambos inspectores abiertos, área de 512 × 512 y zoom automático, se observaron en las dos aplicaciones el borde superior del cuadrado a unos 128 puntos y el comienzo del panel flotante a 615 puntos. La altura del panel es de unos 138 puntos. Persisten diferencias de iconografía, texto y controles de proyecto. La posición se expresa como fracción del lienzo para mantener el punto central al cambiar de zoom o tamaño de ventana.

La varita del fork selecciona zonas contiguas o separadas por color, con tolerancia ajustable y vista previa. Es una implementación propia. No se ha comprobado que el algoritmo de la aplicación comercial sea el mismo. Computer Use verificó la creación de una capa desde un trazo y el rechazo de una capa totalmente transparente. Las pruebas sintéticas cubren la separación diagonal, el canal alfa y la orientación de una máscara que llega al formato del motor. Queda por verificar la creación de máscara por interfaz con un modelo de imagen instalado y la respuesta con lienzos de gran tamaño.

## Historial de versiones · 0.22

En Draw Things se inspeccionaron la tarjeta lateral, la hoja de 447 × 493 puntos y los tres filtros con un lienzo vacío. El estado inicial aparece seleccionado y queda fuera del contador. Imagen generada muestra cero generaciones y ninguna miniatura.

En el fork se comprobaron el primer trazo, la restauración del origen desde la hoja, el avance con Siguiente y la bifurcación al dibujar desde una versión anterior. Más reciente recorre los antecesores de la última edición. Es una interpretación pendiente de contraste con un historial ramificado de Draw Things. El árbol completo sigue disponible en el menú de herramientas. Abrir, duplicar y exportar son acciones propias del fork. No se verificó el contenido del menú original con resultados reales.

Las pruebas de archivos incluyen una configuración de 362 cuadros en una rama de un proyecto portátil, sin inferencia.

## Capas, navegación y entrega · 0.23

La barra de 78 puntos usa filas de 52 puntos, indicador coral y tres botones inferiores enmarcados. Las pestañas de configuración muestran iconos vectoriales. Entre las versiones 0.32 y 0.71, Flujos y Modelos aparecían a continuación de Scripts y PEFT. En 0.72 pasan al menú inferior. El menú del proyecto conserva Guardar flujo. Compartir abre la hoja de macOS con la imagen compuesta o el resultado visible. Se verificó con un trazo sintético y se canceló sin compartir.

Capas permite ocultar y quitar la base, los trazos o la máscara de forma independiente. La base y los trazos tienen opacidad continua. Pintar en un plano oculto lo vuelve visible. Los cambios se conservan en el historial. Se verificaron el canal alfa del PNG, la exclusión de la máscara desactivada y la restauración de la opacidad. La máscara afecta a la inferencia de imagen y no se imprime sobre el PNG.

No se pudo contrastar la organización interna de un proyecto con capas en la referencia vacía. El control del ojo mostró una superficie blanca en la captura del original. Se restauró la selección inicial. La contracción del panel del fork sigue pendiente de contraste. Falta probar el selector de compartir con una película ya existente.

## Modelo desactivado, selección y fuerza · 0.24

Al abrir la aplicación se presenta un lienzo vacío de 512 × 512 sin modelo, con Texto a Imagen seleccionado, fuerza del 100 % y generación bloqueada. Los proyectos guardados conservan su selección. Un cambio de carpeta o una recarga del catálogo ya no elige arbitrariamente otro modelo cuando falta el archivo asociado al proyecto. El selector ofrece Administrar, Desactivado, instalados, Perfil I si está disponible, modelos oficiales y otras entradas. La consulta de recomendaciones sin modelo pide elegir uno local y muestra la propuesta antes de aplicarla.

Se contrastaron el estado inicial y las primeras familias del catálogo con la interfaz de accesibilidad de Draw Things. La captura de la ventana emergente original quedó parcialmente en blanco, de modo que sus dimensiones y los apartados para modelos locales son aproximados. Se comprobaron en la copia de prueba la restauración de Perfil I desde el historial, la cancelación de una recomendación y el cambio de Texto a Imagen a Imagen a Imagen al dibujar.

El campo de porcentaje y los pesos de adaptadores admiten coma o punto. Se comprobó con teclado la correspondencia de 62,5 % y 38,2 % con 0,625 y 0,382 en el deslizador y la introducción de 0,0875 para Turbo. No se ejecutaron inferencias.

## Orden de tarjetas y servidor gRPC · 0.25

Sin modelo, Básico termina en Tamaño de Imagen y Todos continúa con las tarjetas de Avanzado. El acceso a la carpeta de modelos y la actualización del catálogo permanecen en Modelos. Las opciones de muestreo, Control, mosaicos y desplazamiento aparecen con un modelo activo. Se inspeccionó en Draw Things la posición del servidor entre Guardar medios generados en y T.I. Embedding, así como los protocolos gRPC y HTTP. El original permaneció desactivado.

El fork incluye el servidor gRPC del repositorio como proceso auxiliar. El interruptor abre únicamente 127.0.0.1, con puerto configurable, TLS, clave nueva en cada arranque y sin publicación por Bonjour. El auxiliar verifica la respuesta autenticada del método Echo antes de mostrar la dirección. Se comprobaron el inicio, la dirección, la parada desde el panel flotante y desde la tarjeta, y el cierre al desconectar la entrada del proceso.

En 0.25 quedaban pendientes HTTP y la validación de inferencias externas. Las pruebas del servidor usaron Echo sin generación. Las mediciones del proceso principal no incluyen la memoria privada del auxiliar.

## Servidor HTTP y monitor de procesos · 0.26

Se contrastó el selector de protocolos con las dos pestañas observadas en Draw Things. El servidor HTTP del fork usa SwiftNIO y DrawThingsCLILib en un proceso separado. Se tomaron como referencia las rutas y los formatos de Libraries/HTTPAPIServer y los nombres alternativos de Libraries/Invocation. Se optó por autenticación Bearer, una sola imagen por petición y referencias explícitas para evitar usar contenido del proyecto abierto.

Las pruebas con catálogo temporal vacío verificaron las dos rutas GET, las respuestas 422 para solicitudes incompletas de ambas rutas POST y el cierre de los puertos de los dos protocolos. Con un PNG sintético se validaron la lectura de la imagen, la fuerza, el tamaño, el rechazo de modelos de video y los argumentos sin descargas. No se ejecutó la generación de una imagen final ni se probaron clientes externos de terceros.

Se verificaron visualmente las lecturas de memoria de los procesos auxiliares en reposo. Se comprobó por separado el cálculo de intervalos con índices sintéticos, incluidos saltos y cambios de pasada. Falta contrastar tiempos y consumos durante una inferencia real.

## 0.27 · Entradas y duración de video

El catálogo permite elegir texto a video en variantes sin modificador de Wan y Hunyuan Video y en LTX-2 y 2.3 sin modificador o con Kontext. Las variantes Wan con inpainting conservan su entrada de imagen. Texto a video omite el lienzo y utiliza fuerza 1. LongCat centra y recorta su imagen para cumplir la proporción de salida.

La lista de cuadros sigue el cálculo de latentes de LocalImageGenerator. Wan, Hunyuan y LongCat avanzan de cuatro en cuatro a partir de cinco, LTX de ocho en ocho a partir de nueve y MiniMax mantiene sus intervalos de diecisiete. Los proyectos con cantidades antiguas incompatibles ofrecen corregirlas antes de continuar. Se conserva el límite del panel de 257 cuadros para modelos distintos de MiniMax.

En la copia de prueba se comprobó con Computer Use el paso de 56 a 73 cuadros a 24 fps, con estimaciones de 2,33 y 3,04 segundos. Se compararon el zoom, el selector del editor y las tarjetas de herramientas con la ventana original. Los ensayos de seis variantes de video validan argumentos con datos sintéticos. Quedan pendientes la inferencia real, la duración del archivo codificado y la validación de modelos personalizados.

## 0.28 · Scripts

La inspección de Draw Things mostró Local con REPL.js, un preajuste de imagen a imagen al 70 %, Red local y nueve entradas de comunidad. El sistema de accesibilidad identificó esas secciones aunque la captura de Scripts devolvió una superficie blanca. La medición visual de esa pantalla original queda pendiente.

Video Workspace implementa un editor de JavaScript, consola, importación, biblioteca local, catálogo público actualizable, lectura de código bajo demanda y preajuste con historial. Se comprobaron en Panel Review la fuerza 0,7, el cambio de 20 a 18 pasos, la persistencia, la reapertura, la eliminación de la rutina sintética y la descarga para lectura de Flux Auto Workflow. El código comunitario no se ejecutó.

La evaluación usa la API compartida del motor con un subconjunto de operaciones. Cada ejecución parte de un contexto nuevo. No hay sesión REPL persistente, descubrimiento de dispositivos, formularios, manipulación del lienzo, archivos, inferencia automática ni compatibilidad completa con las rutinas de terceros. Las propuestas se revisan por separado y se aplican al flujo activo. Generar sigue siendo una acción independiente.

Se contrastó el actualizador nativo con el índice público y se comprobaron los nueve nombres de archivo en orden. La pantalla se bloqueó antes de verificar el botón de actualización con Computer Use.

## 0.29 · Cronología de muestreo y memoria

El motor local y el monitor comparten una cronología monotónica. Cada aviso de muestreo abre un intervalo y el siguiente lo cierra si los índices son consecutivos y pertenecen a la misma pasada. La medición incluye el aviso terminal y excluye la preparación anterior al primer paso. No se deducen tiempos para callbacks ausentes.

Comparar conserva las medias impresas por el motor y calcula otras a partir de etapas.csv. Para registros anteriores con marcas de tiempo y códigos ANSI se reconstruyen solo secuencias completas. Cada paso se cruza con las lecturas disponibles de GPU, huella, presión y aumento de swap. La tabla exportable identifica las tomas por orden, sin rutas ni prompts. Las lecturas periódicas del dispositivo se realizan en segundo plano, con una muestra inicial antes de invocar el motor.

Se probaron secuencias interrumpidas, dos pasadas e intervalos con presiones diferentes y se contrastaron los cálculos con tres registros locales. No se midió aceleración de la inferencia. La pantalla bloqueada impidió verificar visualmente el nuevo desglose y el diálogo de exportación.

## 0.30 · Importación de SafeTensors

La sección Importar modelo admite un enlace HTTPS directo y una huella SHA-256 opcional. La descarga bajo demanda se escribe por bloques en el directorio elegido y se validan tipo, dimensiones, rangos y longitud del archivo antes de publicarlo en el destino. Sin huella independiente no se verifica la procedencia. La selección, el análisis sin escritura y la conversión siguen siendo acciones separadas. Si cambian la identidad, fecha o tamaño de un componente tras analizarlo, el importador exige repetir el análisis.

Se ensayaron respuestas HTTP sintéticas, cancelaciones, errores de longitud, colisiones y una firma mínima de LongCat reconocida por el importador real sin crear modelos. No se descargaron pesos ni se convirtió un modelo completo. Se inspeccionaron representaciones SwiftUI fuera de pantalla del importador, del botón de actualización de Scripts y del desglose de intervalos con datos sintéticos. La comparación interactiva con Computer Use queda pendiente al desbloquear el Mac.

## 0.31 · Intérpretes de imagen

El menú de Interrogar selecciona uno de cinco intérpretes y conserva la elección en las preferencias del panel. Se distinguen componentes locales y pendientes de descarga. CLIP tiene su propio identificador y no acepta un intérprete de subtítulos. El proceso de análisis valida los pesos y usa los codificadores y decodificadores de SwiftLLM.

Se comprobaron los archivos de vocabulario, los tamaños de los tensores y el recorte vertical adicional de Moondream 2 de mayo sobre un PNG sintético. Las seis rutas rechazaron componentes inválidos. Se revisaron dos representaciones SwiftUI del inspector con y sin una selección alternativa. Falta comparar el menú desplegado con Computer Use. Las pruebas no midieron calidad de descripción ni rendimiento con pesos reales.

## 0.32 · PEFT

La barra sitúa PEFT debajo de Scripts, como en la ventana original inspeccionada. Flujos y Modelos tienen atajos de teclado desde 0.72. El inspector nuevo conecta el entrenamiento local LoRA del motor con carpetas de imágenes y descripciones, ajustes reutilizables, selección de modelos, progreso y control de memoria. El panel distingue la validación sin pesos del inicio explícito del entrenamiento. Se comprueba la identidad, la fecha y el tamaño de los archivos antes de iniciar el proceso. No se calcula un hash del contenido del conjunto de entrenamiento.

La validación sin escritura pasó con un conjunto sintético, incluidas comprobaciones de imágenes duplicadas o ilegibles, presencia de descripciones, archivos ausentes, resolución, rango y versiones incompatibles. Una prueba de la sesión SwiftUI verificó que el botón de entrenamiento siguiera deshabilitado sin pesos y que cambiar los parámetros invalidara la revisión.

Se revisó el renderizado fuera de pantalla de la barra y las tarjetas. La sección PEFT se inspeccionó posteriormente para la versión 0.36. No se entrenaron adaptadores, no se probó una reanudación real y no se verificaron escritura de checkpoints ni cancelación durante el cálculo.

## Ventanas de la versión 0.33

Se verificó la disposición con vistas nativas aisladas en 760 × 580, 986 × 680, 987 × 680, 1024 × 768 y 1440 × 900. El cambio de tamaño conserva las decisiones de cierre manual. El botón lateral recupera la herramienta seleccionada. La comparación con la captura de referencia de 1024 × 768 permitió ajustar la barra de proyecto, las tarjetas, los títulos y los márgenes. Queda pendiente comparar las ventanas compactas con la aplicación original desbloqueada.

## Proyectos y recuperación de resultados · 0.34

Al salir de un proyecto se conservan también los cambios de configuración sin imágenes ni texto. El lienzo inicial sin cambios sigue siendo temporal. La ventana intenta guardar al cerrarse y al finalizar la aplicación si no hay una tarea en ejecución. No se ha validado el cierre con macOS ni la recuperación ante un cierre forzado.

Duplicar una versión crea un proyecto independiente que comparte la ruta al resultado. Renombrar y duplicar no añaden generaciones al contador. Si falta el resultado se ofrece localizarlo desde su versión o desde Proyectos. Se actualiza solo esa versión y se conserva su identificador, fecha y rama. La comprobación del formato no garantiza que el archivo elegido sea idéntico al original.

Una sesión aislada verificó el estado inicial, la reapertura tras cambios de semilla, pasos y ancho, la duplicación con resultado, el rechazo de datos dañados y la recuperación de un PNG reubicado. Se usó una imagen del panel como archivo de prueba. AVFoundation validó en memoria la revinculación de un MP4 reproducible existente y rechazó un PNG con extensión MP4. Falta comprobar la reproducción tras el cambio desde la interfaz y contrastar el comportamiento con la aplicación original.

## Cola de generación · 0.35

Flujos permite encolar versiones, consultar las semillas pendientes, ordenar los lotes, pausar al acabar una toma y cancelar. No se inicia automáticamente al abrir la aplicación. Se guarda un identificador de resultado antes de ejecutar cada toma para reconocer versiones ya escritas al recuperar una interrupción. Falta validar un lote completo con el motor y el montaje de audio reales.

Computer Use confirmó la cola vacía y la imposibilidad de añadir un flujo sin modelo. Una compilación de pruebas aislada con una función de prueba en lugar del motor verificó dos lotes, rechazo de una confirmación obsoleta, pausa, reapertura, error, reintento y finalización. Los tests de archivos comprueban recuperación del resultado confirmado, integridad y orden sin inferencia.

## Comparación PEFT con la aplicación original

Computer Use mostró en el original una hoja de 820 × 615 puntos. La columna de hiperparámetros mide 287 puntos. A la derecha aparecen el conjunto de datos, autocompletado fijo o automático, texto inicial «a photograph» y selección de imágenes. Hay tres pestañas inferiores para modelos LoRA, importación y entrenamiento. Valores observados con modelo desactivado: dimensión 32, escala 1, tasa 0–0,0004, reinicios cada 200 pasos, 512 × 512, 2000 pasos, guardado cada 250, calentamiento 20, acumulación 4, ruido 0,05, desplazamiento 1 y longitud máxima 512. Hay opciones de capas, EMA, entrenamiento ortonormal, memoria equilibrada, pesos en caché y TensorBoard. Se cerró la hoja sin cambiar ajustes ni entrenar.

## 0.36 · Modelos LoRA, Importar y Entrenamiento

Computer Use confirmó las tres pestañas en ambas aplicaciones y el regreso al lienzo básico sin cambiar el proyecto. Se reprodujeron las hojas de 447 × 493 puntos para el catálogo y la importación, y de 820 × 615 para el entrenamiento. Los controles de inicio e importación permanecen desactivados hasta que se cumplen sus requisitos. El menú Administrar de LoRA también abre el catálogo.

La importación usa el conversor de ModelOp en un proceso separado. Se comprobó con un adaptador sintético v1, en modo automático y manual, manteniendo entradas anteriores del catálogo. Los archivos dañados, nombres repetidos y escalas no válidas se rechazan. El menú tiene 31 familias del motor. El original ofrece además Stable Video Diffusion, que el conversor incluido no admite. No se comprobó una conversión por arquitectura.

El selector local mostró un adaptador en la carpeta de la copia de prueba frente a dos en el original. El fork ofrece localizar, copiar la palabra de activación y verificar pesos. Falta el control de eliminación del original. El modo automático de datos reutiliza archivos de texto locales. Falta la descripción automática mediante un intérprete visual. Los ajustes incorporan límites de aprendizaje, reinicios, ruido, desplazamiento, intervalo de difusión y longitud de texto. Quedan pendientes el selector visual de tamaños de entrenamiento, capas entrenables, EMA, TensorBoard y la verificación con entrenamiento real.

## 0.37 · Controles avanzados de entrenamiento

Se compararon con Computer Use el selector de dimensiones, proporciones, semilla, capas y opciones de entrenamiento. El panel incorpora tamaños independientes del lienzo, multiescala, interruptores por grupo e índices de bloques según la arquitectura. Los planes nuevos usan recorte centrado e inicialización ortogonal. EMA comienza desactivada. Los valores 0,05 y 0,10 son una elección del fork.

La validación sin entrenamiento de FLUX.2 resolvió 16 grupos de pesos en cuatro bloques y seis en dos bloques. La prueba aislada de TensorBoard escribió y volvió a leer un evento sintético. Quedan por verificar las curvas de un entrenamiento real, ambos adaptadores EMA y la reanudación. Siguen pendientes las diferencias de catálogo y descripción automática señaladas en 0.36.

## 0.38 · Descripción de imágenes para PEFT

Computer Use mostró que Automático en la referencia desactiva el campo fijo e inicia la descarga de Moondream 1 y SigLIP. El fork deja Fijo seleccionado al abrir, elige Moondream 1 al pasar a Automático y solicita confirmación antes de descargar. Se comprobó en la interfaz que Crear está deshabilitado al faltar componentes. La lista permite escoger también Qwen, BLIP2, dos variantes de Moondream 2 o solo textos locales.

Al crear un conjunto, los textos existentes tienen prioridad. Las descripciones que faltan se calculan una por una en procesos locales independientes. Se pueden revisar y corregir en la última copia de la sesión. Guardar invalida la validación previa. Se probaron con entradas sintéticas los textos vacíos, la precedencia, la cancelación, el fallo del intérprete y el rechazo de cambios externos o fuera de la copia. La edición se revisó mediante un renderizado de SwiftUI con datos de prueba.

Se comprobó por separado la inferencia local con los pesos verificados de Moondream 1. Con una imagen uniforme y un círculo rojo en fondo blanco devolvió descripciones de personas inexistentes. Al desactivar Flash Attention se obtuvo exactamente el mismo texto para el círculo. El paquete conserva la selección de aceleración del motor. El texto requiere revisión manual. Queda pendiente la prueba completa de un conjunto con el motor real y la comparación con fotografías de referencia.

## 0.39 · Cuadrícula, encuadre y controles inferiores

La comparación con Computer Use a 1024 × 768 puntos mostró un lienzo de 512 × 512 encajado en un cuadrado de 373 puntos, con 16 celdas por lado. La cuadrícula del fork usaba dos orígenes independientes y celdas fijas de 24 puntos. Ahora se dibuja una sola vez desde los límites del área de generación. Se conserva la fase durante el arrastre y el cambio de escala. El rótulo se ajusta al borde visible y se oculta si no cabe.

Se verificaron 35 combinaciones de escala y desplazamiento, el recorte por ambos ejes y la salida completa del área visible. Computer Use confirmó Rellenar sin recortar el rótulo y los atajos de reducción, ampliación y ajuste al área con lecturas de 80 %, 100 % y 125 %. Se revisaron la lupa, el desplegable, la separación de herramientas y el deslizador de historial en reposo. El menú de escala conserva ocho incrementos finos. No se confirmó por interacción la selección de +8,33 %. Los umbrales de 12 y 48 puntos para cambiar la densidad de cuadrícula son una decisión del fork pendiente de contraste en otras resoluciones.

## 0.40 · Editor flotante e historial de texto

Con Computer Use se inspeccionaron las herramientas de lienzo, su vista contraída y el editor positivo en la referencia. Se volvió al lienzo sin editar los textos originales. El editor del fork usa una barra desplazable de acciones, estilos, acceso a inversiones textuales, menú de texto y entrada de imagen. Se comprobó la apertura del gestor de inversiones, sin importar pesos. La ubicación del acceso directo es una decisión del fork. Las funciones de todos los iconos originales todavía requieren contraste.

El divisor ajustable distribuye el espacio entre ambas descripciones y admite doble clic para igualarlas. Se probó el cambio de 50 a 57 % por accesibilidad. El historial incluye el borrador antes de la pausa de escritura, muestra ambos textos al recorrer la barra y mantiene hasta 100 entradas en memoria. Se verificó con dos textos sintéticos que deshacer y rehacer el negativo conserva el positivo. Se revisó el diseño con datos sintéticos a 1024 × 768 y 760 × 580. Queda pendiente comparar el comportamiento del editor negativo con un proyecto de referencia desechable.

Se comprobó por accesibilidad la secuencia de foco positivo → negativo → positivo al abrir y ocultar la segunda descripción.

## 0.41 · Pincel y borrador dentro de la selección

La ayuda de la varita en la aplicación de referencia indicó que se puede aplicar el borrador o el pincel solo a la selección. En la copia aislada del fork, Computer Use seleccionó 94.772 píxeles de un círculo de prueba y arrastró el pincel de fuera a fuera. El trazo quedó limitado al círculo en el lienzo y en la miniatura de historial. Se comprobó que al ocultar la superposición, deshacer, rehacer y pasar al borrador se conservaba el recuento. Deseleccionar quitó la restricción para los trazos futuros. Se revisó el panel en 1024 × 768 y 760 × 580.

Los trazos comparten una imagen de recorte independiente de la máscara de generación. Se verificaron por píxel el dibujo, el borrado, la pintura y la eliminación de máscara, la exportación y la reimportación con recursos deduplicados. La composición falla si no se puede recuperar el recorte necesario. El archivo portátil usa la versión 2 cuando contiene recortes y la versión 1 en los demás casos. Falta contrastar con un proyecto de referencia desechable los gestos exactos y la visualización de los límites de la selección. No se hizo inferencia.

## 0.42 · Administración local de LoRA

Comparación en macOS con la ventana de 447 × 493 pt del original. Se ajustaron la jerarquía de texto, los iconos, los colores y el espacio entre grupos. Los catálogos pueden mostrar cantidades distintas según la carpeta seleccionada.

En PEFT → Modelos LoRA → Importar, la copia local lee la ficha de custom_lora.json junto al archivo elegido y verifica sus claves en una copia temporal. El original queda en su carpeta. La papelera guarda los pesos y su archivo auxiliar dentro de .VideoWorkspace-LoRA-Trash. Otras aplicaciones que compartan esa carpeta perderán acceso al adaptador hasta restaurarlo desde el menú superior. No se libera espacio y la ficha permanece registrada.

La prueba sintética comprueba la integridad de la copia, cambios en la ficha, pares incompletos, duplicados, recuperación y colisiones con enlaces. Quedan pendientes los LoHa reales, dependencias externas y pruebas de inferencia. La revisión visual no movió archivos de usuario.

## 0.43 · Galería de versiones

Se compararon las tres pestañas de la hoja del original y de Video Workspace en un lienzo vacío. Ambas muestran 0 Ediciones con la miniatura inicial y 0 Generaciones sin miniatura. Se ajustaron el borde, el pictograma, la tipografía y los símbolos del selector. La caché usa miniaturas de hasta 288 px y un límite orientativo de 32 MiB.

En la galería, el clic secundario comparte las opciones de la lista lateral. Las flechas desplazan la selección y Intro abre la revisión. Se probó en macOS una copia de desarrollo con 17 revisiones sintéticas en memoria. Se alcanzó la última fila incompleta y se verificó la restauración de la semilla 1, la selección de la revisión 1 y las opciones del menú. El recorrido por teclado es una extensión local. Falta comparar ramas con generaciones reales del original.

## 0.44 · Menú del proyecto e indicaciones integradas

El menú del título ofrece cargar, renombrar, exportar y comenzar un proyecto. La importación y la exportación usan el archivo de proyecto propio en carpeta .vwproject. Sigue pendiente la interoperabilidad con el formato nativo de Draw Things. Los accesos a la biblioteca y a guardar el flujo permanecen debajo de las acciones del original.

Se incorporó TextLibrary al módulo TextHistory de SwiftPM para usar las 16 indicaciones integradas del repositorio sin leer archivos personales. La elección sustituye la descripción positiva y conserva la negativa. Con Computer Use se comprobó en la copia aislada la apertura del editor, el texto elegido, el retorno al borrador vacío con Deshacer, un nuevo título y la cancelación del cambio de nombre. No se inició inferencia.

Los lienzos nuevos usan Untitled seguido de un número. Si dos proyectos guardados tienen el mismo nombre, la biblioteca y el submenú muestran sufijos estables derivados de sus identificadores. Las revisiones existentes no cambian. Se revisó la barra con ventanas de 1024 × 768 y 760 × 620 pt.

## 0.45 · Importación experimental de proyectos SQLite

El selector Cargar proyecto admite la carpeta portátil y una copia SQLite consolidada. El proceso auxiliar copia primero la base, lee las tablas de historial y convierte los tensores NNC a PNG. Se rechazan archivos con WAL o diario pendiente. La importación pasa por las comprobaciones del archivo portátil, asigna identificadores nuevos y no instala modelos.

Se usaron los esquemas tensor_history.fbs, tensor_data.fbs y text_history.fbs del repositorio. La prueba de macOS abrió dos bases sintéticas. En la primera, la galería mostró tres versiones y la rama activa dos. La miniatura recuperó el color del tensor y al abrir la raíz se recuperaron los textos positivo y negativo. La segunda usó TensorData y una máscara binaria de valores 2 y 3. El panel Capas mostró la imagen y la máscara por separado. Los dos archivos mantuvieron su SHA-256 tras la importación.

La reconstrucción de padres entre linajes es aproximada. Se selecciona la revisión más reciente del linaje mayor. No se reproduce el cursor guardado, cada ajuste avanzado ni el montaje audiovisual. Las imágenes se convierten a PNG de 8 bits. No se ha verificado un archivo exportado por la interfaz original. La exportación sigue siendo .vwproject.

## 0.46 · Posición y escala de capas

La tabla TensorData separa cada plano de imagen y máscara. El lector toma la posición con signo menos el desplazamiento del área de generación, aplica el zoom y normaliza el resultado por ancho y alto. El tamaño se calcula con el cociente entre el zoom del área y la escala del tensor. Esta interpretación está probada con datos sintéticos y pendiente de contraste con proyectos reales. Las imágenes conservan los píxeles fuera del recorte. Las máscaras binarias se colocan en el lienzo y se combinan por unión. Al mover una capa posteriormente, la máscara de generación sigue en el lienzo.

En Capas, las cuatro flechas activan el desplazamiento de una imagen sobre el lienzo. El contorno identifica el plano activo. Al soltar, se registra la transformación. Los proyectos con tamaños de capa explícitos se guardan en el formato portátil 3 para que los lectores anteriores no pierdan la geometría al abrirlos. Se mantienen los formatos 1 y 2 para proyectos sin esos tamaños.

Se verificaron por píxeles desplazamientos con signo, recorte, escala, traslación, unión de máscaras y reapertura. El renderizado SwiftUI fuera de pantalla mostró la misma composición en la galería y en el lienzo. La pantalla se bloqueó durante la prueba con Computer Use. Quedan pendientes el arrastre interactivo y la comparación con originales con varias capas.

## 0.47 · Clips del historial y pistas de audio

La importación experimental asocia las revisiones mediante clip_id e index_in_a_clip según los esquemas públicos de History. El visor conserva los huecos si faltan cuadros. El icono de película de la lista y la galería abre el cuadro elegido. Las flechas recorren la secuencia y la barra espaciadora activa o pausa la reproducción. Abrir versión lleva al lienzo el cuadro seleccionado.

El lector de tensores recupera audio mono o estéreo en bloques de 8192 muestras. Usa la frecuencia nominal del modelo y estima la frecuencia a partir de la duración si difiere más del 3 %, siguiendo la lógica del CLI. Esto presupone que la pista cubre todo el clip. El formato portátil 4 conserva una única copia del WAV. La pista de salida no se convierte en referencia de inferencia. La exportación de una sola versión omite la pista compartida.

Se comprobaron los índices fuera de orden, la duración, las muestras de ambos canales, la forma de onda, las referencias compartidas, huecos y duplicados. Se inspeccionaron las vistas de SwiftUI renderizadas fuera de pantalla con dos imágenes sintéticas y una pista de prueba. No se reprodujo ni codificó video. Falta comprobar el transporte interactivo, la sincronización y los proyectos reales del original.

## 0.48 · Referencias de movimiento y voz

La tarjeta Flujos distingue la voz enviada al modelo de la pista que sustituye el audio de salida. Al desactivar el montaje se conserva lo que entregue el motor. H3 puede sintetizar sonido y LongCat puede devolver la voz de entrada. El selector ofrece las combinaciones de la arquitectura elegida. La combinación triple sigue siendo experimental.

Antes de cada toma, incluso en cola, se vuelven a comprobar las entradas audiovisuales activas. La voz requiere una primera lectura de muestras con AVAudioFile. El montaje requiere una pista con duración positiva y el movimiento requiere además decodificar el primer cuadro. La tarjeta compara las duraciones con la estimación basada en cuadros y frecuencia del modelo. Los avisos de recorte, silencio o prolongación del último cuadro son informativos.

Se verificaron voz con y sin montaje, audio inactivo, pistas de tipo incorrecto y rechazo de URL remota con materiales de prueba locales. La comparación visual fuera de pantalla usó una pista WAV breve. La tarjeta es una ampliación propia. También se comprobó la lectura del primer cuadro y la duración de dos MP4 locales con el WAV de prueba en modo triple. Falta validar la sincronización de la inferencia y la interacción en ventana. La lectura inicial no garantiza que todo el archivo esté intacto.

## 0.49 · Estado del intérprete y adaptación de las herramientas

El borrador de descripción, la puntuación y el proceso de análisis pertenecen a la sesión. Al cambiar de panel o reducir la ventana se conserva la edición. El texto positivo invalida CLIP cuando cambia su contenido. La semilla, el texto negativo, las máscaras de generación y los nombres de las capas no cambian la imagen analizada. Se descartan los datos al restaurar una revisión, cambiar de proyecto o sustituir la imagen visible. Usar descripción guarda el texto en el historial. El borrador sin aplicar se mantiene en memoria.

La barra del editor adapta la cantidad de accesos directos al espacio disponible. Las opciones de abrir y pegar imagen siguen en el menú de texto. Se ajustaron la cuadrícula, la ayuda de Modelo, el icono de lienzo vacío y la geometría de las tarjetas de herramientas frente a la referencia de 1024 × 768.

Se comprobaron las reglas de invalidación con pruebas de Swift y la sesión con vistas fuera de pantalla. Los textos del editor son datos de prueba. Falta contrastar la interacción con el intérprete en una ventana activa y validar los demás modelos de análisis.

Computer Use mostró en el original el interruptor de CLIP, tres pestañas y la versión Lienzo borrado. En una copia firmada y aislada de 0.49 se verificó en una ventana real que al ocultar herramientas aparecen Abrir imagen y Pegar imagen en la barra del editor. Al restaurar el panel se conserva el menú Opciones de texto. ScreenCaptureKit no permitió verificar el desplegable abierto. Se revisaron imágenes de SwiftUI a 760 × 580, 987 × 660 y 1024 × 768.

## 0.50 · Historial de texto por rama y menú Imagen

En Draw Things, Computer Use confirmó la orden Generar del menú Imagen. Video Workspace comparte la acción y la confirmación de lotes con el botón del panel. No se le asigna un atajo nuevo. El menú Opciones de texto de la copia de prueba mostró las ocho acciones de imagen, importación de texto, intercambio, guardado y vaciado que quedaron pendientes en 0.49.

Al abrir un proyecto o cambiar de versión, el deslizador reconstruye las últimas cien parejas distintas consecutivas de descripciones siguiendo los padres de la versión elegida. No incorpora hermanos ni versiones posteriores. Se siguen conservando en memoria las pulsaciones agrupadas durante la edición. El historial que se recupera en disco corresponde a versiones guardadas y ediciones importadas.

El lector SQLite recupera el segmento asociado a cada versión con imagen y los segmentos contiguos de la última rama en proyectos de solo texto, hasta el límite del deslizador. Los proyectos completos pueden contener texto intermedio. Exportar una sola versión o duplicarla omite esas ediciones. Falta reconstruir los saltos entre segmentos sin imagen intermedia en proyectos mixtos y contrastar la posición de lectura guardada por el original.

La prueba nativa de 0.50 mostró Generar desactivado con catálogo vacío. La sesión de SwiftUI restauró dos versiones y volvió a la inicial sin incorporar el texto de la posterior. Las pruebas de SQLite verificaron segmentos de texto positivo y negativo, rangos UTF-16 con emoji, precedencia de la descripción explícita y ausencia de duplicados al compartir cursor. El archivo portátil conservó la rama activa al reasignar identificadores.

## 0.51 · Posiciones independientes de imagen y texto

Se contrastaron ImageHistoryManager y TextHistoryManager con dict.fbs y SQLiteWorkspaceDictionary del paquete Dflat que compila el proyecto. El importador lee los cuatro valores de posición y rama del espacio de nombres predeterminado. Mantiene la descripción usada al generar cada imagen separada del texto que muestra el editor. Un cursor sin rama se acota al recorrido disponible. Si la rama explícita no existe se indica una recuperación parcial.

El historial de texto enlaza segmentos contiguos con estado de frontera idéntico, incluidos los proyectos mixtos. Se resuelven las redirecciones de TextLineageNode y se conserva una ventana de hasta cien estados. No se intenta unir segmentos separados por un hueco ni inferir ramas cuando faltan enlaces. Si un proyecto mixto no guarda una posición de texto explícita se usa el texto de la imagen seleccionada.

La copia local almacena la posición importada en Position.json. Al abrir desde Proyectos se recupera mientras no se haya guardado otra versión. El archivo completo incluye los cursores recuperados. Una versión aislada omite el historial intermedio y los cursores. Se verificaron los campos de Dflat, la selección de una rama antigua, la posición fuera de rango, la separación de espacios de nombres, las ediciones UTF-16 y el rechazo de una rama sin relación con la imagen activa. Faltan proyectos exportados reales y la persistencia general de cada desplazamiento posterior en el editor.

En la comprobación integral se convirtió una base SQLite sintética de tres versiones con el ejecutable firmado. Tras importar la carpeta y reabrir el proyecto se conservaron la primera imagen y la segunda de tres posiciones de texto. El cambio de proyecto no creó versiones adicionales. La vista del editor se inspeccionó en SwiftUI fuera de pantalla.

## 0.52 · Tablero de referencias

El menú de Herramientas abre Referencias. También se puede añadir una imagen desde el menú de importación del lienzo. La posición en el panel derecho y el intervalo de pesos de cero a dos son decisiones de Video Workspace. La ventana original con el modelo desactivado no expuso este tablero en accesibilidad.

La lectura experimental sigue tensor_moodboard_data.fbs e ImageHistoryManager. Cada versión recupera sus entradas por rama, tiempo e índice desde los tensores shuffle. Las entradas desactivadas o de peso cero permanecen en el proyecto y se excluyen de la inferencia. La cola comprueba los archivos activos. El formato portátil 5 copia cada archivo una sola vez y conserva el orden, los pesos y los identificadores. Los ajustes copiados al portapapeles no transfieren las referencias.

DrawThingsCLILib carga los archivos locales con su proporción original, sin usarlos como lienzo. Las referencias adicionales se anexan a las pistas shuffle con pesos independientes. Su efecto depende de la arquitectura, el modificador y Control. Algunos modelos solo comprueban que el peso sea positivo y otros no admiten las pistas. El tablero no sustituye la imagen principal obligatoria en los flujos de video con imagen.

Se inspeccionaron las vistas de SwiftUI de Herramientas y Referencias con tres imágenes sintéticas. Se cargaron dos tensores activos con pesos 0,625 y 1,25. El tercero estaba desactivado. Se probaron la reordenación, el cambio de ruta, el guardado y la reapertura. Falta verificar una inferencia completa con pesos compatibles, así como el arrastre interactivo y la fototeca.

La prueba del ejecutable firmado recuperó dos referencias con identificador de tensor compartido, pesos distintos e índices insertados en orden inverso. Se comprobó que la imagen del tablero no apareciera en el lienzo ni en otras versiones de la base de prueba.

## Compatibilidad de referencias · 0.53

El selector rápido y la biblioteca filtran por tipo de entrada. Es una ampliación propia. El tablero avisa si el modelo solo usa la primera referencia activa o si hace falta una red de Control. Para buscar esa red se filtra por la arquitectura del modelo seleccionado. Una incompatibilidad conocida de Control o una entrada obligatoria ausente impiden iniciar el flujo. Los avisos sobre el uso del tablero por el modelo son orientativos.

Se revisaron capturas de las tres vistas de SwiftUI con un directorio de modelos vacío e imágenes sintéticas. El catálogo de prueba contiene 414 modelos base y 50 entradas auxiliares. Según sus metadatos, 85 modelos admiten el tablero directamente y 10 redes de Control pueden leerlo. Al seleccionar SDXL Base se mostraron dos de esas redes. Los filtros de video se solapan. Los resultados describen lo que admite la integración actual y no garantizan una inferencia correcta con cada archivo. Queda por contrastar el comportamiento con modelos personalizados y pesos reales.

## Profundidad en Capas · 0.54

El menú de importación y el botón de añadir capa aceptan mapas desde archivos, Fotos y el portapapeles. Se puede desactivar o quitar el mapa. Se guarda como medio independiente en el formato portátil 6 y queda excluido de la composición PNG. Cuando Control está activo, el motor local recibe el mapa como pista de profundidad de un canal con recorte centrado. Para aprovecharlo hay que seleccionar una red que use profundidad. Se conserva el mecanismo del motor para estimarla a partir del lienzo si no se proporciona un mapa y hay un estimador compatible instalado.

Se revisó la vista SwiftUI de Capas fuera de pantalla. Con un patrón sintético de 128 × 128 se comprobó la salida de 64 × 32 con un canal y extremos −1 y +1. Las pruebas cubren el mapa desactivado al reabrir, el traslado de su archivo y la igualdad de dos exportaciones con y sin mapa. Se importó un tensor de profundidad de SQLite junto a una máscara y una imagen independientes en una sola rama.

La lectura de profundidad nativa convierte a PNG de 8 bits y puede perder precisión. En superposiciones se prioriza el último plano. Faltan contrastar esa regla, la apariencia con mapas reales y la respuesta del motor con pesos reales. La disposición del control es propia. Computer Use permitió leer el menú Imagen del original pero no capturar sus capas en esta comprobación.

## Vista inicial y proporciones · 0.55

Computer Use confirmó en Draw Things la selección Normal, ambos ejes a 512 píxeles y el 20 % en los reguladores. Al inspeccionar el botón de ancho se produjo un incremento a 576 píxeles y el regulador pasó al 23 %. Se restablecieron y comprobaron 512 × 512 y Normal en el original. El intervalo 128–2048 es una inferencia a partir de esos dos puntos y del paso de 64. En el fork, cuando una dimensión supera 2048, ambos reguladores pasan a 128–4096. El botón de la cifra aumenta un paso y el menú secundario permite reducir o abrir Forma libre.

El carrusel de AppKit centra la proporción activa al calcular el ancho del panel. Se ajustaron las pestañas, iconos, sombras de grupo, color del panel derecho y posición del contador de tomas. Se comparó la captura de referencia de 1024 × 768 con la vista SwiftUI y se revisó la ventana de 760 × 620. La captura en vivo del original solo mostró parte de la barra izquierda, por lo que se utilizó la referencia guardada para la comparación visual. Se mantienen Flujos y Modelos en la barra lateral, los avisos de archivos y las ayudas específicas del fork.

Las pruebas de tamaño cubren el incremento, la orientación, los límites y la escala compartida. Falta comprobar el desplazamiento con trackpad en el nuevo carrusel, calibrar otras familias de modelos y comparar el comportamiento del editor durante un cambio de tamaño en vivo.

## Imágenes y ajustes de Control · 0.56

Capas permite importar, desactivar y retirar la imagen personalizada de Control de forma independiente de la profundidad, la máscara y el lienzo. Se conserva al quitar una red o cambiar de modelo. El formato portátil 7 identifica proyectos con la imagen de Control desactivada para impedir que una versión antigua la aplique inadvertidamente. Se ajustaron los reguladores de peso, inicio y fin al estilo de Fuerza.

La importación de una copia SQLite recupera los tensores custom de cada versión y sus regiones. También recupera la entrada seleccionada, la lista ordenada de bloques y el indicador noPrompt. Se transmite ese indicador con los parámetros de la red, aunque su efecto depende del motor. Los proyectos con varias instancias del mismo archivo reciben un aviso y se conserva la última configuración de ese archivo.

La prueba del ejecutable utilizó el mismo identificador para el lienzo y la guía, con colores distintos. Se verificaron el aislamiento de ramas, las dimensiones de varias regiones compuestas, la importación de segmentación, el rechazo de un código desconocido y la integridad del SQLite de origen. Se comprobaron por separado el JSON para el motor y la reapertura de un proyecto portátil con la guía desactivada.

Se inspeccionaron las vistas SwiftUI de Capas y Control fuera de pantalla con imágenes sintéticas y un IP Adapter del catálogo. Falta contrastar el panel con un proyecto poblado de Draw Things. Las regiones se componen en un PNG de 8 bits. Siguen pendientes las pistas de pose, boceto y paleta del historial nativo, y la prueba con pesos reales.

## Bocetos de Control · 0.57

Desde Capas se puede dibujar un boceto nuevo, editarlo o importarlo desde Fotos, archivo o portapapeles. El editor usa tinta negra sobre blanco y un fondo translúcido cuando hay una referencia. Admite pincel, goma, selección por color, deshacer y rehacer independientes. Listo devuelve al lienzo. El ojo de Capas activa o desactiva la guía. El formato portátil 8 conserva el archivo, los trazos y las selecciones. La guía queda fuera de la composición PNG y de la máscara de generación.

El motor local recibe la guía cuando una red activa solicita scribble. El puente usa ImageConverter.scribbleRGB de LocalImageGenerator. Se comprobaron los tres canales y el umbral con los valores 0, 128, 129 y 255. Las pruebas de píxeles también cubren el borrado sobre la imagen importada, el recorte de un trazo, la desactivación, la reapertura y la igualdad de la exportación con y sin guía. La prueba SQLite recuperó dos regiones de una rama y comprobó que las demás versiones no heredaran el boceto.

Se revisaron las vistas SwiftUI de edición y desactivación fuera de pantalla. La distribución del editor es propia. Las zonas superpuestas conservan la tinta más oscura y el archivo importado se ajusta al tamaño del lienzo. Queda contrastar la colocación con proyectos reales, probar los gestos interactivos y evaluar una inferencia con una red compatible. Continúan pendientes pose y paleta.

## Paleta de color · 0.58

Capas permite pintar una paleta, extraerla de una imagen, ocultarla y localizar el adaptador de color de Stable Diffusion v1 en Modelos. Abrir la ficha no inicia una descarga. Cada celda representa 64 × 64 píxeles. El formato 9 guarda los canales RGB en el flujo. La paleta sirve de guía y queda fuera de la composición exportada.

Se comprobó el editor de 12 × 22 celdas con datos sintéticos para 768 × 1408, la miniatura de Capas y la ficha del adaptador. Las pruebas cubren orientación, muestreo, trazos, escalado, visibilidad, reapertura y conversión al intervalo de −1 a 1 del motor. La importación de historial lee color_palette y coloca la guía en las coordenadas de la versión.

La distribución del editor es propia. Queda compararla con una paleta activa de Draw Things y evaluar la salida del adaptador en una inferencia real.

## Editor de poses · 0.59

Capas → + → Crear pose permite ajustar las 18 articulaciones de cada figura, moverla entera y trabajar con hasta ocho figuras. El límite es una elección de Video Workspace. El editor conserva una pila de deshacer independiente. Aplicar activa la guía, que se guarda con coordenadas normalizadas en el formato 10. La miniatura permite editarla, ocultarla o quitarla. El botón de búsqueda filtra el catálogo de Control.

La rama de pose de LocalImageGenerator admite una guía RGB independiente de la imagen de control. La implementación dibuja las articulaciones y extremidades sobre negro en sRGB a la resolución de salida. Las conversiones de rango siguen customRGB(true) del motor. Las pruebas con imágenes sintéticas cubren la orientación y los canales, los límites del movimiento, el archivo de proyecto y el rechazo de una figura incompleta.

El editor es propio. Queda contrastarlo con el original, verificar la inferencia con pesos compatibles y decodificar las poses de los historiales nativos. No se interpretan tensores de estructura desconocida como coordenadas.

## Vista inicial y zoom · 0.60

La inspección de accesibilidad de Draw Things confirmó Auto, 100 %, dimensiones de 512 × 512, fuerza al 100 % y CLIP apagado. A 1024 × 768 se comparó la vista con la referencia en esas condiciones. El área de generación tiene 373 puntos de lado y empieza a 128 puntos del borde superior. El panel inferior empieza en torno a 615 puntos. Se ajustaron las ayudas y controles de Modelo, LoRA, Fuerza y CLIP, los iconos de importación, historial y editor de texto y el contraste de los interruptores. El título del servidor indica el protocolo elegido.

Se inspeccionaron capturas SwiftUI aisladas de Básico, Avanzado y Todos, de la ventana de 760 × 580, de las dos descripciones a 987 × 740 y del lienzo a 1460 × 900. Las vistas aisladas no muestran los botones del marco de macOS. Siguen existiendo diferencias de texto, símbolos, tratamiento de materiales y accesos laterales. Flujos y Modelos conservan accesos propios.

Desde macOS 14 el pellizco usa el punto inicial del gesto y actualiza el porcentaje durante la ampliación. En macOS 13 se mantiene el centro. Las pruebas comprueban que el punto conserva sus coordenadas relativas con tres ajustes, tres anclas y cinco factores de escala, incluidos los topes del 10 % y el 600 %. Falta contrastar el gesto en un trackpad físico con Draw Things.

## Intercambio de configuraciones · 0.61

Copiar conserva el formato privado de Video Workspace y, con modelo elegido, añade texto JSON con ajustes de JSGenerationConfiguration. Importar y pegar admiten un diccionario de ajustes, una configuración con nombre o una lista como custom_configs.json. Se pueden revisar las entradas individualmente y guardarlas en Mis configuraciones. Aplicar requiere el modelo instalado. La opción de exportar guarda una lista con nombre y excluye descripciones, imágenes, voz, vídeos, ubicaciones de archivos y nombres del proyecto. Los nombres de los archivos de modelo, LoRA y Control forman parte de la configuración.

Se validó una configuración sintética con MiniMax H3, 768 × 1408, 56 cuadros, 8 pasos, semilla 1503, Turbo 0,0625 y un Control de prueba. La prueba aislada combinó el JSON con los valores por defecto de JSGenerationConfiguration, ejecutó createGenerationConfiguration y volvió a codificar el objeto nativo. El segundo ciclo dio el mismo diccionario. Los controles incluyen intervalos, prioridad, entrada y lista de bloques. Se verificaron las 68 fichas del catálogo local y se inspeccionaron el menú y la vista previa fuera de pantalla.

Queda comprobar el intercambio con la aplicación comercial. El formato externo no representa las rutas multimedia, el modo experimental de referencias ni la secuencia propia de semillas. Si el modelo permite el modo actual, este se conserva. Se rechazan archivos de más de 4 MB, listas de más de 512 entradas, lotes paralelos, archivos repetidos dentro del mismo grupo y parámetros incompatibles. Los adaptadores se ordenan por archivo al enviar la configuración al motor. Los campos desconocidos del diccionario de generación se indican en la vista previa. Una semilla −1 conserva la semilla del proyecto.

## LoRA de transparencia · 0.62

La lista de LoRA muestra si está disponible el decodificador auxiliar indicado en LoRAZoo. En modelos oficiales incompletos permite solicitar los componentes que faltan con confirmación. El menú local ofrece mostrar el decodificador en Finder y verificar su SHA-256. La papelera retira solo el adaptador, de modo que un decodificador compartido continúa disponible.

Al copiar un adaptador registrado en custom_lora.json se revisan los campos alternative_decoder y alternative_decoder_version. La copia incluye el decodificador y el archivo externo de tensores si existe. Se comprueban cuatro formas de convolución de TransparentVAEDecoder, incluidos los canales latentes de FirstStage. Con una referencia SHA-256 local se exige que coincida el archivo del decodificador. Si hay un decodificador del mismo nombre se comparan ambos archivos y sus datos externos antes de reutilizarlo. Los conflictos cancelan la copia.

Se inspeccionaron la lista filtrada a dos LoRA oficiales de transparencia y la vista de importación con un índice de prueba aislado. AdapterChecks.py ensaya metadatos NNC sintéticos, archivos externos, colisiones, reutilización y reversión. Estas pruebas no demuestran la integridad de todos los pesos personalizados ni la generación de un PNG transparente con un modelo real.

## Refinador y etapa de LoRA · 0.63

Avanzado y Todos muestran Refinador cuando se selecciona un modelo. El selector busca por nombre, archivo o familia y consulta ModelZoo.isCompatibleRefiner. Excluye el propio modelo y separa los que tienen todos sus archivos locales de los que necesitan revisión en Modelos. La selección conserva el resto de los parámetros avanzados y permite ajustar el inicio entre 0 y 100 %. Como valor inicial propio se usa el 85 % de GenerationConfiguration.default. Desactivar el refinador conserva los pesos LoRA y elimina las asignaciones de etapa.

El selector de LoRA considera el modelo principal, el refinador y la excepción de Kandinsky 2.1 con v1. Auto corresponde al modo all del motor. La tarjeta indica las etapas compatibles. Un LoRA conocido que no corresponde a ninguna etapa o está asignado a una incompatible impide iniciar la toma. Si faltan los metadatos de arquitectura de un LoRA local, queda sin confirmar. La vista previa de configuración indica el segundo modelo, el inicio y la etapa de los adaptadores.

Se verificaron las vistas nativas con entradas SDXL del catálogo e índices de disponibilidad sintéticos. Se comprobaron la exclusión de una familia incompatible, el rechazo de componentes ausentes, el cambio de refinador y la desactivación. Las pruebas cubren el paso de parámetros al motor, intercambio JSON e importación de ramas sintéticas de historial. Falta contrastar la tarjeta con el original con modelo activo y verificar la transición durante una inferencia real.

## Corrección de alta resolución · 0.64

- Avanzado y Todos permiten ajustar las dimensiones iniciales en incrementos de 64 píxeles y la fuerza de la segunda pasada. Los atajos 1,5× y 2× aparecen cuando ambas dimensiones permiten la escala exacta. LTX muestra el estado del escalador latente correspondiente.
- Si la salida se reduce por debajo del tamaño inicial, se ofrece recalcular la primera pasada. La máscara y una fuerza reducida pueden cambiar la ruta de inferencia.
- La vista previa, el intercambio JSON y el lector de historial conservan los ajustes. La lectura del historial convierte bloques de 64 a píxeles.
- Comprobación visual con SwiftUI a 1024 × 768 y tarjeta de 292 puntos. El original tenía el modelo desactivado, por lo que queda por comparar la tarjeta con un modelo activo.
- Metal procesó guías sintéticas de uno y tres canales de 128 × 96 a 64 × 32, 192 × 128 y 128 × 96. Se comprobó la forma y una muestra constante. El backend de CPU de la operación de NNC no admite reducción. Queda por verificar la inferencia con modelos reales.

## Controles según el modelo · 0.65

Avanzado y Todos consultan la arquitectura del modelo en el catálogo. La vista previa de las configuraciones utiliza la misma selección.

| Arquitectura | Ajustes | Valores iniciales del motor |
| --- | --- | --- |
| Stable Cascade, etapa C | Pasos, guía y desplazamiento de la etapa B, que sustituye a la corrección genérica de alta resolución | 10, 1 y 1 |
| Kandinsky 2.1 | Pasos de la etapa previa, peso de CLIP y uso de la descripción negativa | 5, 100 % y activado |
| Stable Video Diffusion | Movimiento, ruido de referencia y guía inicial | 127, 2 % y 1 |

Los valores se pueden editar con teclado, flechas o deslizador. Restablecer la tarjeta elimina las excepciones de esa familia y conserva otros ajustes. El motor puede aplicar las recomendaciones del modelo al resolver las opciones omitidas.

Se revisaron las tres vistas SwiftUI a 1024 × 768 y las tarjetas aisladas a 282 puntos. Se comprobó el intercambio JSON, los argumentos del motor y la independencia de las ramas de un historial SQLite sintético. Queda por contrastar el aspecto con cada modelo activo en el original y validar la inferencia.

## Descripciones por codificador · 0.66

En el editor inferior, el botón Abc muestra los codificadores que admiten un texto positivo independiente en el motor local. FLUX.1 y Hunyuan Video usan CLIP-L. SD3 y SD3 Large añaden OpenCLIP-G. HiDream I1 también permite T5. El texto negativo sigue siendo común.

La primera activación copia la descripción positiva. Desactivar un campo conserva su borrador y devuelve el control a la descripción general. El punto junto al nombre indica un campo activo. Cambiar de modelo limpia estos campos en el flujo actual. Las versiones del proyecto conservan sus propios textos. El historial de edición de la descripción principal sigue limitado a los dos textos generales.

Las configuraciones compartidas excluyen los textos y sus interruptores. Un proyecto completo sí contiene estos datos. La importación de ajustes externos indica los campos de texto omitidos. El lector de historial nativo conserva los textos por rama, incluidos borradores inactivos y campos activos vacíos.

Se revisaron el panel a 1024 × 768 y 836 × 650 y el editor aislado de HiDream I1. Se probaron argumentos locales, ajustes compartidos, archivo de proyecto e historial sintético. Pendiente comparar el menú original con un modelo compatible activo y validar la inferencia.

## Aceleración y memoria por paso · 0.67

- Avanzado y Todos muestran TeaCache según el catálogo y los coeficientes del motor. MiniMax H3 usa First Block Cache, que compara cada modalidad por separado. Se puede ajustar el umbral, el intervalo y el número máximo de saltos consecutivos.
- MiniMax H3 admite Sol Attention con inicio y tau. Su uso efectivo requiere Metal Flash Attention habilitado. Wan permite ajustar el bloque y el contexto de la inferencia causal. Los controles no activan automáticamente estas opciones al seleccionar un modelo.
- Se conservan los parámetros en JSON y al recuperar ramas del historial nativo. Se verificaron las tarjetas de MiniMax H3, Wan y FLUX.1 en SwiftUI a 1024 × 768.
- Comparar tomas muestra la fracción de lecturas con presión elevada y los picos observados de Metal, RSS, memoria no libre y comprimida por intervalo. La exportación añade estas cuatro columnas al final. Un dato ausente queda vacío. Los intervalos incluyen la hora inicial y excluyen la final.
- Verificación con muestras sintéticas y lectura de registros anteriores. Queda por medir la aceleración, la calidad y la sincronía con inferencias controladas y contrastar el aspecto con los modelos activos en el original.

## Varita y panel flotante · 0.68

Computer Use confirmó el área de generación, la importación de imagen, Auto y el zoom al 100 %. El menú Imagen del original expone Generar. Se cerraron los menús sin iniciar una toma ni modificar el proyecto.

El primer clic define una zona. Nueva, Añadir, Restar e Intersecar determinan cómo se combina el siguiente clic con la selección. Al cambiar la tolerancia o Contiguo se recalcula solo el último clic sobre la máscara previa. Invertir actúa sobre el conjunto completo. Reiniciar permite empezar otra selección sin abandonar la herramienta.

La vista previa mantiene la composición original durante la selección. Se puede usar como límite de un trazo, como máscara o como recorte en una capa. Una región transparente puede servir de máscara. Crear capa requiere al menos un píxel visible. Se verificaron los modos con imágenes sintéticas, incluidos bordes transparentes, diagonales y selección vacía.

Esta implementación es propia. La accesibilidad del original no identifica todos los botones de la varita, por lo que queda pendiente confirmar la correspondencia exacta de sus acciones.

Se revisó el panel flotante con una selección activa a 1024 × 768 y 760 × 580. Se corrigió el contraste del modo seleccionado y del control de contigüidad.

## Máscaras nativas con regiones y alfa · 0.69

El lector admite los códigos de región 0 a 4 de LocalImageGenerator y conserva los cinco bits superiores de alfa mediante un PNG monocromo de ocho bits. El formato portátil 11 identifica estas máscaras. Los proyectos que solo tienen máscaras convencionales siguen usando el formato previo que corresponda a sus demás datos.

En Capas se indica cuándo la máscara contiene códigos nativos. La intensidad de la superposición refleja los bits de alfa y las zonas automáticas dependen de la combinación de regiones. El escalado usa el vecino más cercano. El pincel asigna 2 y la goma asigna 3. Fuera del trazo se conservan los bytes originales.

Pruebas con tensores SQLite sintéticos, recorte con origen negativo, escala, alfa, edición, guardado y reapertura. Se comprobó el mapa de entrada del motor sin ejecutar inferencia. Se revisó el lienzo a 1024 × 768 con dos intensidades y el panel de capas abierto.

Cuando se superponen planos se conserva la última región distinta de 3 y se protege el exterior. Es una decisión de composición del fork que requiere contraste con proyectos reales. Los códigos reservados 5 a 7 no se interpretan. La vista previa no simula el comportamiento de un decodificador transparente.

## Posición de imagen, texto y ramas · 0.70

La lectura nativa incorpora el lienzo vacío implícito cuando el primer instante almacenado es 1. Si el cursor explícito indica un antecesor compartido de la rama principal se conserva el recorrido hasta su final. Las discontinuidades del historial se indican al importar.

El deslizador muestra un menú de ramas cuando hay más de un final. Al elegir una versión intermedia se conserva la rama actual cuando es compatible. En otra rama se usa el final descendiente más reciente. La selección y el final se guardan en Position.json, separado de las versiones. El editor guarda también la posición de deshacer y rehacer al recorrer los textos de una versión guardada sin otros cambios pendientes.

Las pruebas de SQLite cubren el lienzo inicial implícito y el antecesor compartido. Con un almacén temporal y sesiones SwiftUI independientes se comprobó la reapertura de una rama de cuatro versiones, la recuperación del texto, rehacer, exportar y registrar un ajuste posterior. Se revisó la vista del árbol a 1024 × 768 y el deslizador a 760 × 580.

Pendiente contrastar con ramas reales reasignadas por la aplicación original. Cuando falta una relación inequívoca se sigue infiriendo el padre por linaje y tiempo lógico.

## Inicio del movimiento y del audio · 0.71

La tarjeta Referencias permite elegir por separado el inicio del movimiento y del audio. La miniatura de movimiento se decodifica en memoria. Cambiar de archivo reinicia el inicio de esa pista. El botón de ajuste elige el número de cuadros admitido más próximo a la duración restante según los fps del modelo. Cada pista tiene su propio botón y ambos ajustan la misma duración de salida.

Los tiempos se conservan en el flujo y en paquetes de proyecto de formato 12 cuando hay desplazamientos. Los archivos antiguos empiezan en cero. El motor lee el video desde el instante seleccionado y busca la muestra de audio antes de remuestrear. La sustitución opcional de la pista final utiliza el mismo inicio de audio. Se rechazan inicios fuera de la pista antes de generar.

Se comprobó la tarjeta SwiftUI a 270 puntos con duraciones de prueba, la reapertura del proyecto y la lectura de dos clips locales. A 24 fps se compararon los tres canales de cada píxel de un tensor de 16 × 16 a 0,25 s con el cuadro de índice 6. En PCM a 32 kHz se verificó que el pulso de la muestra 9000 pasa a la 1000. La sincronía de la inferencia conjunta, el montaje final y la precisión de búsqueda en audio comprimido quedan pendientes.

## Barra lateral y navegación por teclado · 0.72

Computer Use confirmó las cuatro entradas principales de Draw Things y el estado seleccionado de Configuraciones. La barra usa ese orden y permite plegar el inspector pulsando la sección activa. La etiqueta Configuraciones se ajusta en una línea para evitar dividir la palabra. La cuadrícula se atenúa bajo la parte superior de la ventana.

El primer botón inferior abre Flujos, Modelos y Capas. El menú del proyecto también abre Flujos. En Visualización → Paneles, las teclas ⌘⌥1 a ⌘⌥9 abren Proyectos, Configuraciones, Scripts, PEFT, Flujos, Modelos, Capas, Rendimiento y Herramientas, en ese orden. Son accesos propios de Video Workspace. El atajo abre el panel incluso cuando está seleccionado. PEFT y Modelos se inhabilitan durante una ejecución.

El botón de rendimiento y el de visibilidad de herramientas conservan sus funciones. La cuenta y los servicios de red del original siguen pendientes.

Se revisaron las vistas SwiftUI en 1024 × 768 y 760 × 580. A 760 puntos se invocó la navegación en una vista alojada fuera de pantalla y se comprobó el panel visible después de abrir Capas, Configuraciones, Rendimiento, Proyectos, Scripts, Herramientas y Flujos. Falta probar la entrega de las combinaciones de teclas desde el menú del sistema en una ventana activa.

## Instantáneas SQLite de imagen · 0.73

En Proyectos → Intercambio SQLite o desde el menú del proyecto se puede exportar el lienzo de entrada de una versión de imagen. Se crea un archivo nuevo con nombre único en la carpeta elegida. La operación no actualiza bases abiertas. Para guardar las capas separadas, medios auxiliares y vídeo se mantiene la exportación completa de Video Workspace en formato .vwproject.

La copia incluye la composición visible en RGB o con alfa, una máscara visible independiente, los textos positivo y negativo, las variantes por codificador y parámetros de imagen. Las referencias a modelos, LoRA y Control guardan nombres y ajustes. No se copian los pesos, las rutas de origen, los mapas de Control ni el tablero. La imagen se representa como un plano en tensordata. El historial contiene una instantánea y el estado de texto actual.

Se usan las tablas y campos de tensor_history.fbs, tensor_data.fbs y TextHistoryNode del repositorio. La versión de FlatBuffers es la misma que usa Dflat. El almacenamiento de imágenes y máscaras utiliza NNC y los nombres de ImageHistoryManager. La importación ahora recupera también recorte y dimensiones de acondicionamiento, puntuaciones estéticas, RestoreFormer, CFG Zero, compresión, calibración de color y Snapback.

Las pruebas leen las tablas con SQLite y FlatBuffers de Python, comprueban la integridad, los identificadores y el rechazo de sobrescritura, y reimportan con el ejecutable. Se compararon PNG de imagen opaca y máscara por bytes. Una prueba adicional comprueba píxeles transparentes y opacos. Se revisaron la tarjeta y el resultado de preparar, exportar y reabrir un dibujo con máscara en SwiftUI fuera de pantalla.

La compatibilidad con la aplicación original sigue sin comprobarse. No se abrió ni se escribió ningún proyecto personal. Quedan pendientes la validación de índices secundarios Dflat, las miniaturas, los clips y la edición de un historial completo en Draw Things.

## Historial SQLite de imágenes · 0.74

Proyectos → Intercambio SQLite permite guardar todas las versiones del proyecto de imagen. El menú del proyecto y las acciones de la lista ofrecen la misma opción. El exportador guarda el resultado PNG de las versiones con salida y la composición visible en las demás. En 0.74 cada versión usaba un plano con máscara independiente. En 0.75 se separan las capas visibles de las versiones sin resultado. Las imágenes idénticas y las máscaras de igual tamaño y contenido se almacenan una sola vez. Si la salida ampliada ocupa el plano completo se conserva su resolución original.

La rama elegida recibe el linaje superior. Los demás finales se recorren hasta el primer antecesor ya asignado. El diccionario Dflat guarda las posiciones de imagen y texto según ImageHistoryManager y TextHistoryManager. Las descripciones se segmentan cada 50 modificaciones UTF-16. Una entrada adicional en el espacio video_workspace_parent conserva la relación de origen cuando dos ramas secundarias se bifurcan. La interpretación de esa entrada es propia de Video Workspace.

El conjunto de pruebas cubre siete versiones, bifurcaciones anidadas, un resultado sintético, la selección intermedia, fechas, 66 estados del editor de texto, identificadores duplicados, ciclos y un final ajeno a la rama elegida. Se comprobó visualmente la reapertura de cuatro versiones con dibujo, máscara, texto y selección de rama en vistas SwiftUI aisladas.

La escritura es experimental y se limita a archivos nuevos. No se ha verificado la lectura en Draw Things. Los cambios simultáneos de texto positivo y negativo se codifican como dos modificaciones consecutivas. Las acciones se traducen a los motivos del esquema original. Desde 0.76 se admiten los grupos completos de cuadros indexados. Los proyectos .vwproject conservan los archivos auxiliares, resultados y capas por separado.

## Capas editables en SQLite · 0.75

Las instantáneas y las versiones de imagen sin resultado conservan la base y las capas visibles en filas TensorData ordenadas de abajo arriba. Cada plano lleva coordenadas con signo y dimensiones en píxeles. Una máscara de lienzo se asocia a un plano de tamaño completo o se almacena en una fila independiente para no desplazarla ni cambiar su tamaño. Los trazos visibles de pintura y máscara sin selección externa se guardan también como puntos editables en Video Workspace, con las operaciones de goma en su orden original. Las selecciones externas, las máscaras con una base importada y los grupos de trazos que exceden 8 MiB de datos de edición se conservan como imágenes. Los resultados generados siguen usando su PNG a resolución completa.

Cuando un giro o una opacidad requieren dibujar la capa, SQLite contiene tanto su representación visible como el tensor de origen. El espacio video_workspace_layer del diccionario Dflat identifica el tensor y los ajustes editables por linaje, tiempo e índice. Video Workspace recupera la posición fraccionaria, extensión, nombre, giro, escala y opacidad. Al faltar los metadatos adicionales utiliza los planos nativos. La interpretación de los ajustes adicionales es propia de Video Workspace.

La copia puede incluir píxeles de capas visibles fuera del lienzo. El diálogo lo advierte. Las capas ocultas y las de opacidad cero se omiten en cada versión. Una capa oculta ahora puede estar visible en una versión anterior del historial. Para conservar todas las capas ocultas y los trazos individuales se mantiene el formato .vwproject.

Las pruebas con SQLite y FlatBuffers verifican las coordenadas, el orden, la máscara independiente, el comportamiento sin metadatos propios y el rechazo de coordenadas no enteras en TensorData. La prueba incluye un plano de trazo recortado y comprueba que no se almacene la ruta de su selección. La sesión carga la imagen base incluso al crear el lienzo después de restaurar el proyecto. La compatibilidad directa con la aplicación original todavía no está verificada.

Se comparó una región de 368 × 350 píxeles del lienzo de prueba antes y después de exportar y volver a abrir en Video Workspace. La escena contenía una base al 70 %, dos capas visibles, giro de 32 grados, una capa oculta sin archivo, pintura y máscara. Para cada píxel se midió la mayor diferencia absoluta entre sus canales sRGB, en escala 0–255. Con los trazos rasterizados 1.109 de 128.800 píxeles superaban 5 unidades. Al restaurar los puntos, la diferencia máxima fue 1,77 unidades redondeada hacia arriba y la media fue 0,0031. Es una comparación de la misma aplicación en un caso sintético.

## Historial SQLite de clips · 0.76

Proyectos muestra el número de clips, cuadros y pistas de audio. El intercambio conserva grupos completos de imágenes indexadas, la posición de cada cuadro, las dimensiones y la frecuencia de fotogramas. Cuando faltan cuadros o hay datos incompatibles, la tarjeta indica el motivo y ofrece guardar el proyecto .vwproject. Este último formato conserva también los archivos MP4 y los flujos de vídeo sin cuadros indexados.

La pista de salida se guarda como un tensor de audio mono o estéreo. El espacio video_workspace_audio_rate del diccionario Dflat registra la frecuencia en Hz. Al abrir bases sin este dato se mantiene la estimación anterior. La prueba recupera exactamente 16.000 muestras estéreo por canal a 32 kHz con dos cuadros a 24.000/1.001 fps. Comprueba también un grupo sin audio y el rechazo de índices repetidos, recuentos, frecuencias y pistas incompatibles. Los resultados PNG se cargan aunque la sesión se restaure antes de montar el lienzo.

Se utilizaron imágenes sintéticas y pulsos de prueba sin generar vídeo. La lectura por Draw Things sigue pendiente de verificación.

## Memoria local de MiniMax H3 · 0.77

El generador de una toma prepara los vocabularios a demanda y desactiva la caché de pesos de su espacio temporal. Libera temporales del grafo tras codificar el texto y antes de decodificar. La opción se guarda en cada flujo. El motor confirma la versión H3 antes de aplicar los cambios.

Pruebas sintéticas en macOS con dos procesos por modo y por caso, en orden activado, desactivado, desactivado, activado. Sin cargar pesos ni generar contenido. La preparación incluye construir el generador y acceder al tokenizador Qwen3 de H3. Metal se mide como incremento de currentAllocatedSize respecto al inicio del ensayo.

| Temporal FP16 | Preparación base / optimizada | RSS máximo medio base / optimizado | Metal retenido base / optimizado |
| --- | --- | --- | --- |
| Tensor independiente | 5,79 / 0,48 s | 781 / 374 MB | 2,51 / 2,51 MB |
| Suma del grafo | 6,20 / 0,53 s | 786 / 378 MB | 271,01 / 2,57 MB |

La suma de un tensor de 16384 × 8192 consigo mismo dejó 256 MiB menos retenidos tras la etapa. La asignación durante la operación fue igual en ambos modos. Se verificaron los 1 048 576 elementos de un tensor independiente de 1024 × 1024 conservado por el llamador. Los argumentos de inferencia coinciden con la opción activada y desactivada. Queda pendiente medir el muestreo y comparar la calidad de salida con pesos reales.
