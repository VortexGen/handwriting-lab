# Handwriting Lab

Banco de pruebas Android para comparar reconocimiento de escritura con los mismos
trazos, en el Galaxy S25 Ultra con S Pen. Flutter 3.44.8, Dart 3.12.2 en la versión
de referencia, Android SDK 36 y JDK 17 o 21. La app guarda las capturas de forma local.

## Compilar e instalar

Desde `handwriting_lab/`:

```sh
flutter pub get
dart format .
flutter analyze
flutter test
flutter build apk --debug
flutter build apk --release
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

Con ADB autorizado también puedes usar `flutter run`. Después de instalar los modelos,
desactiva Wi‑Fi y datos móviles para comprobar la inferencia sin conexión.

## Instalar modelos

| Motor | Instalación | Entrada y salida |
| --- | --- | --- |
| ML Kit en-US y es-MX | En **Modelos**, pulsa **Descargar** para cada idioma. La pantalla informa si la descarga falla. Cada idioma tiene su propia fila. | Trazos con coordenadas originales y tiempos convertidos de µs a ms según el SDK. Todos los candidatos en orden del motor. |
| PP-FormulaNet-S v2 | En **Modelos**, importa `model.onnx` y `tokenizer.json` del export ONNX `pp-formulanet-s-v2`. | Imagen 384×384, un canal, una sola salida de ids y decodificación ByteLevel a LaTeX. Una hipótesis, sin beam search. |
| TrOCR | Descarga `onnx/encoder_model.onnx`, `onnx/decoder_model.onnx` y `tokenizer.json` de [onnx-community/latex_finetuned-ONNX](https://huggingface.co/onnx-community/latex_finetuned-ONNX/tree/cdc13b093c439bb894fd11d8bbd8d237ed16a257). Importa los tres archivos en **Modelos**. | RGB 384×384, media/desviación 0.5, encoder y decoder sin caché, generación voraz a LaTeX con tope de 128 pasos. |
| UniMERNet | Reservado en `lib/models/unimernet_runner.dart`. Pendientes los pesos ONNX, el tokenizer y la forma de entrada del checkpoint elegido. | No participa en la evaluación. |

Los archivos instalados se comprueban contra los tamaños y SHA‑256 fijados en
`ModelBundle`. El tokenizer histórico de PP se puede reconstruir desde la
configuración oficial con `tools/pp_tokenizer.py`. La auditoría registra cómo
se identificó el archivo ONNX histórico y qué falta verificar.

En desarrollo puedes usar `--dart-define=PP_MODEL_DIR=/ruta` o
`--dart-define=TROCR_MODEL_DIR=/ruta`. Las rutas corresponden al dispositivo
y deben ser legibles por la app. Registra el código evaluado con
`--dart-define=LAB_COMMIT=$(git rev-parse HEAD)` al compilar.

Para PP se rasterizan los trazos oscuros sobre blanco. Se ajusta el encuadre a las
marcas con su grosor, se escala el lado mayor a 384 y se centra el dibujo. Después
se invierte la escala de grises (tinta blanca sobre fondo negro) y se aplica
`(px / 255 - 0.7931) / 0.1738`, con forma `[1,1,384,384]`. TrOCR usa el dibujo
en negro sobre blanco y tres canales.

Un modelo ausente o incompatible produce una fila con su motivo. Puedes consultar el
detalle nativo y la pila de error, si existen, tocando **Estado**. El procesamiento continúa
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
3. En **Evaluar**, selecciona un motor, una estrategia de cascada o el modo
   de revisión manual. **Evaluar set** usa las capturas guardadas.
   **Evaluar lienzo** usa el dibujo actual. **Comparar estrategias** ejecuta
   los flujos sobre los mismos trazos.
4. Toca Top‑1, Top‑5 o Estado para revisar candidatos, orígenes, tokens y
   errores. Toca un resumen para ver la cobertura por categoría. Exporta
   `benchmark-v2.csv` o `benchmark-v2.json`.

La exactitud literal conserva símbolos, comandos y capitalización. El CER usa
distancia de Levenshtein en puntos de código Unicode sobre texto con espacios
normalizados. La equivalencia estructural compara formas matemáticas sin
evaluarlas. En G22 se puntúa la línea completa y se exponen puntuaciones
separadas para los fragmentos. La cobertura distingue éxitos, fallos y
capturas ausentes en los casos aplicables.

La cascada conserva la lectura de ML Kit y agrega alternativas con su origen.
Sus señales de activación incluyen geometría de tinta y desacuerdo entre
lecturas iniciales. El modo de revisión manual ejecuta todos los motores.
Las exportaciones registran tiempo total y las etapas de cascada, incluidas
las fallidas.

Consulta el [informe de auditoría](docs/auditoria-reconocimiento.md) para
reproducir las comparaciones Python/Flutter y revisar las limitaciones de
validación.

## Añadir un motor

Implementa `ModelRunner` en un archivo en `lib/models/` y agrega una entrada al mapa
`_runners` de `lib/benchmark.dart` para incluirlo en F. Puedes darle un selector
propio añadiendo un valor de `Flow` y su plan. Los plugins ML Kit y ONNX se llaman
a través de sus canales Android con versiones fijadas. Puedes retirar una de esas
dos dependencias de `pubspec.yaml`, ejecutar `flutter pub get` y compilar con los
motores restantes. Quitar ONNX desactiva ambos motores de imagen.
