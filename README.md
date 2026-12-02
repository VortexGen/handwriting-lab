# Handwriting Lab

Banco de pruebas Android para comparar reconocimiento de escritura con los mismos
trazos, en el Galaxy S25 Ultra con S Pen. Flutter 3.44.8, Dart 3.12.2 en la versión
de referencia, Android SDK 36 y JDK 17 o 21. La app guarda las capturas de forma local.

## Compilar e instalar

Desde `handwriting_lab/`:

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Con ADB autorizado también puedes usar `flutter run`. Después de instalar los modelos,
desactiva Wi‑Fi y datos móviles para comprobar la inferencia sin conexión.

## Instalar modelos

| Motor | Instalación | Entrada y salida |
| --- | --- | --- |
| ML Kit en-US y es-MX | En **Modelos**, pulsa **Descargar** para cada idioma. La pantalla informa si la descarga falla. Cada idioma tiene su propia fila. | Trazos con coordenadas originales y tiempos convertidos de µs a ms según el SDK. Hasta 8 candidatos distintos, en orden del motor. |
| PP-FormulaNet-S v2 | En **Modelos**, importa `model.onnx` y `tokenizer.json` del export ONNX `pp-formulanet-s-v2`. | Imagen 384×384, un canal, una sola salida de ids y decodificación ByteLevel a LaTeX. Una hipótesis, sin beam search. |
| TrOCR | Descarga `onnx/encoder_model.onnx`, `onnx/decoder_model.onnx` y `tokenizer.json` de [onnx-community/latex_finetuned-ONNX](https://huggingface.co/onnx-community/latex_finetuned-ONNX/tree/main). Importa los tres archivos en **Modelos**. | RGB 384×384, media/desviación 0.5, encoder y decoder sin caché, generación voraz a LaTeX con tope de 128 pasos. |
| UniMERNet | Reservado en `lib/models/unimernet_runner.dart`. Pendientes los pesos ONNX, el tokenizer y la forma de entrada del checkpoint elegido. | No participa en la evaluación. |

Para PP se esperan exactamente **308 743 113 B** para `model.onnx` y
**1 389 396 B** para `tokenizer.json`. El SHA-256 conocido de los pesos es el
**prefijo `b44b1112`**. El selector verifica tamaños y prefijo antes de reemplazar
los pesos instalados. Hace falta conseguir esa exportación exacta. El repositorio
no incluye un URL para ella ni el hash completo.

En desarrollo puedes usar `--dart-define=PP_MODEL_DIR=/ruta` o
`--dart-define=TROCR_MODEL_DIR=/ruta`. La ruta corresponde al dispositivo y debe
ser legible por la app. Para estos directorios el lab comprueba tamaños. Verifica el
prefijo SHA-256 antes de colocar los pesos PP allí. El selector suele funcionar mejor
en Android con almacenamiento restringido.

Para PP se rasterizan los trazos oscuros sobre blanco. Se ajusta el encuadre a las
marcas con su grosor, se escala el lado mayor a 384 y se centra el dibujo. Después
se invierte la escala de grises (tinta blanca sobre fondo negro) y se aplica
`(px / 255 - 0.7931) / 0.1738`, con forma `[1,1,384,384]`. TrOCR usa el dibujo
en negro sobre blanco y tres canales.

Un modelo ausente o incompatible produce una fila con su motivo. Puedes consultar el
código y mensaje nativo, si existe, tocando **Estado**. El procesamiento continúa
con los demás motores. La compatibilidad del grafo PP, la carga de TrOCR y las
descargas ML Kit requieren verificación en Android con los archivos instalados.

## Capturar y evaluar

1. En **Lienzo**, selecciona cada caso G01–G24, sigue su indicación y guarda con
   **Guardar Gxx**. Para fracciones, radicales, potencias, integrales y sumatorias,
   dibuja la notación indicada por la ficha, incluido el acomodo bidimensional.
   **Dedo** habilita el toque. El S Pen gana prioridad si se superpone con un toque.
2. El menú del lienzo importa o exporta un caso individual con `strokes`, o el
   set completo con las capturas guardadas. Cada trazo es una lista de puntos
   `{x,y,pressure,timestampMicros,deviceKind}` en orden de captura. Comparte ese
   JSON para repetir el benchmark sobre la misma tinta.
3. En **Evaluar**, selecciona A–F. **Evaluar set** usa las capturas guardadas.
   **Evaluar lienzo** usa el dibujo actual. F ejecuta A–E secuencialmente sobre
   los mismos trazos, incluyendo la variante de idioma elegida para la cascada.
4. Toca Top‑1, Top‑5 o Estado para abrir el detalle. **CSV** guarda la tabla
   como `results.csv`. El archivo de ejemplo trae únicamente el encabezado.

ML Kit usa la referencia de texto. PP y TrOCR usan la referencia LaTeX. En G22,
LaTeX representa solo el fragmento matemático y texto representa toda la línea.
Si un caso de texto puro carece de LaTeX, los modelos de imagen se ejecutan, pero
no se le asigna puntuación a esa fila. La cascada usa la referencia del motor
que emitió su lectura. Compara ExpRate junto con la cobertura y la referencia.

Se recortan espacios al inicio y al final y se colapsan secuencias de blanco a un
espacio. La comparación conserva símbolos, acentos, comandos LaTeX y capitalización.
ExpRate es el porcentaje de Top‑1 exactos entre filas con inferencia y referencia.
CER es la distancia de Levenshtein en puntos de código Unicode dividida por la
longitud de la referencia normalizada. La latencia de imagen incluye rasterizado,
preprocesado, inferencia y decodificación. Para ML Kit mide la llamada de reconocimiento.
La cascada suma las latencias de reconocimiento exitosas que ejecutó. Se excluyen
descarga e inicialización explícita de sesiones de las mediciones de inferencia.

## Disparo de la cascada

La primera lectura se prueba con caracteres permitidos y una pila de delimitadores
`()`, `{}` y `[]`. Se pide una lectura PP cuando esta comprobación falla, cuando
hay una barra horizontal con tinta por encima y por debajo, cuando se detecta un
radical de un trazo o cuando dos trazos rectos se cruzan y falta el signo `+` en
la lectura. Un menos aislado y una cruz acompañada por `+` dejan la lectura inicial.
Las señales son heurísticas de geometría y escala de lienzo. Si PP falla o devuelve
una lectura inválida, se conserva la lectura inicial, si existe, junto con el motivo.

## Añadir un motor

Implementa `ModelRunner` en un archivo en `lib/models/` y agrega una entrada al mapa
`_runners` de `lib/benchmark.dart` para incluirlo en F. Puedes darle un selector
propio añadiendo un valor de `Flow` y su plan. Los plugins ML Kit y ONNX se llaman
a través de sus canales Android con versiones fijadas. Puedes retirar una de esas
dos dependencias de `pubspec.yaml`, ejecutar `flutter pub get` y compilar con los
motores restantes. Quitar ONNX desactiva ambos motores de imagen.
