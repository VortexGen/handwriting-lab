# Auditoría de reconocimiento

El árbol de trabajo original estaba limpio en `6dc15ee0b95907f93d28bfef8bf6846cad165364`. La rama de reparación se creó desde ese commit. Se leyó la rama de referencia de SigmaFlow mediante GitHub. No se escribió en ese repositorio.

El `results.csv` de Git es una plantilla de una línea. Su SHA‑256 sigue siendo `797c7f35777518312d49af788f7a955b45f035d3fc6f098ee48ac5daaf3e9154`. No contiene el CSV con los resultados históricos citados. El golden set incluye 24 referencias y ningún trazo. La app sigue usando el mismo identificador Android, archivo local `captures.json` y esquema de puntos. Se buscó una exportación existente y ADB no enumeró ningún dispositivo. No se instalaron APK ni se ejecutó ninguna operación sobre los datos del teléfono.

## PP-FormulaNet-S v2

| Dato | Evidencia |
| --- | --- |
| Exportación histórica | Alias local `pp-formulanet-s-v2`. ONNX de 308 743 113 B, SHA‑256 `b44b1112caaa45609cc1b2abdb495b976e846cf20ec65306ccbb64a05bf7b18d`. Tokenizer de 1 389 396 B, SHA‑256 `5f25bb5f4f4ebc32b18a600406be5c52329e4e265df56d6c2f2313b507d274d7`. [Manifiesto histórico](https://github.com/VortexGen/sigmaflow/blob/integrate/consolidacion-2026-11-19/android/app/src/main/kotlin/dev/sigmaflow/sigmaflow/FormulaModelStore.kt) |
| Origen del ONNX histórico | [VortexGen/ink-formula-lab, 6c53480f17aab89e75e63d9116ed49b06c635d61](https://github.com/VortexGen/ink-formula-lab/blob/6c53480f17aab89e75e63d9116ed49b06c635d61/scripts/prepare_pp.py). La receta original fija Paddle 3.0.0 y Paddle2ONNX 2.1.0. Reconstrucción comprobada byte por byte. IR 8 y opset 18. |
| Referencia alternativa trazable | [PaddlePaddle/PP-FormulaNet-S en 0572450e501be9eb1b1cdb7e00fccf4b22fab4df](https://huggingface.co/PaddlePaddle/PP-FormulaNet-S/tree/0572450e501be9eb1b1cdb7e00fccf4b22fab4df), formato Paddle |
| Configuración de la alternativa | [inference.yml](https://huggingface.co/PaddlePaddle/PP-FormulaNet-S/blob/0572450e501be9eb1b1cdb7e00fccf4b22fab4df/inference.yml), entrada de referencia `x` de un canal a 384×384, tope 1024 declarado por el codificador de etiquetas, BOS 0, PAD 1, EOS 2 y UNK 3 |
| Código de referencia de preprocesamiento | [PaddleX en d4505dd6ae878c7ce73d0d35e5dddd57095e625d](https://github.com/PaddlePaddle/PaddleX/blob/d4505dd6ae878c7ce73d0d35e5dddd57095e625d/paddlex/inference/models/formula_recognition/processors.py) |

La alternativa Paddle sirve para establecer una referencia identificable, con su propio grafo, pesos y configuración. No se instaló como sustituto. El tokenizer de Paddle se reconstruyó desde `config.json` como JSON compacto UTF‑8. Su SHA‑256 coincide con el manifiesto histórico. Esta coincidencia establece el origen de los bytes del tokenizer. El manifiesto de SigmaFlow remite a la receta de Ink Formula Lab. Esa receta usa la misma revisión upstream de Paddle. Se reconstruyeron tanto la entrada sin corregir como la salida histórica de la receta y ambas coincidieron con sus respectivos hashes. Los IDs se resuelven a partir del tokenizer instalado, y el runner comprueba la declaración de entrada que entrega ONNX Runtime antes de ejecutar el grafo.

PaddleX recorta márgenes por umbral de grises, escala conservando la relación de aspecto con bilineal y después `thumbnail`, y centra el resultado con padding negro. Conserva la polaridad de la imagen recortada, de modo que tinta negra sobre blanco puede tener fondo blanco dentro del recorte y padding negro fuera. El perfil Original de Handwriting Lab rasteriza la geometría de tinta a 384×384, centra las marcas con su grosor y después invierte todo el raster. Ambos aplican media 0.7931 y desviación 0.1738. El grosor dependiente de presión pertenece al rasterizador del laboratorio. La referencia Paddle recibe una imagen y no tiene ese paso. [SigmaFlow FormulaImage.kt](https://github.com/VortexGen/sigmaflow/blob/integrate/consolidacion-2026-11-19/android/app/src/main/kotlin/dev/sigmaflow/sigmaflow/FormulaImage.kt) confirma recorte por canal rojo con umbral 200, escalado filtrado de una pasada y padding negro con normalización directa.

La comparación reproduce el preprocesamiento de la referencia PaddleX para entradas monocromáticas, desde el mismo PNG generado por Flutter. Ambas salidas fueron `float32[1,1,384,384]` y tuvieron rango aproximado −4.56329 a 1.19045. La media y desviación de la referencia fueron −1.506 y 2.856. En Flutter fueron −3.695 y 2.049. Error absoluto máximo 5.75374 y error absoluto medio 3.89375. [Distribuciones y formas](../benchmarks/pp-preprocessing.json).

El perfil Flutter **PaddleX** ahora es el predeterminado de PP. Usa el mismo raster y reproduce recorte, bilineal, reducción bicúbica, centrado y padding negro. Los tensores de Flutter y Python tuvieron diferencia absoluta máxima 4.77e−7 y media 1.60e−9 sobre ese raster. El ONNX histórico generó exactamente los mismos IDs con ambos tensores. El selector conserva el perfil **Original** para repetir la comparación. [Estadísticas de paridad](../benchmarks/pp-preprocessing-paddle.json).

La exportación sin corregir desde el Paddle fijado es el insumo exacto de la receta histórica. Mide 308 743 097 B y su SHA‑256 es `6d24333f86478d765fe6fa6fc3bd8061c52044433aafda18399f49cde3fe4d6a`. Tiene IR 8, opset 18, entrada `x` FLOAT `[batch,1,384,384]` y salida `fetch_name_0` INT64 `[batch,secuencia]`. El grafo Paddle de origen tiene SHA‑256 `2c8fc31a94d461a7325fe06e8cbaa5db6c5658c490f74d3d6116defe8c859d6f` y sus parámetros `b6392296d16e2a9f414c0a751d7ccbd1bd9d8272b68aab72df1d3875f35a7489`. Se verificó la alternativa en Python. La app sigue exigiendo el par histórico.

Python ORT **1.28.0 y 1.29.0** reproducen `INVALID_ARGUMENT` en `Loop.0 → If.3 → Identity.669` antes de devolver la primera salida. Dentro del `else_branch`, el primer y único tensor que entra a `Identity.669` es `p2o.pd_op.full.17.0`. El tensor de salida `p2o.yield.5`, FLOAT declarado escalar, se calcula con forma `{1}` y no cabe en el resultado escalar que reservó ORT. La llamada Python no preasigna ninguna salida. En **1.32.0** el grafo aún genera advertencias de tamaños internos, pero completa las tres inferencias. Los IDs con el tensor oficial fueron idénticos a Paddle 3.3.1 en las tres repeticiones de ambos runtimes, incluido el prefijo de tres BOS y el EOS. El texto fue `| + |` para la figura que pretendía representar `1+1`. Con la entrada de Flutter original el mismo ONNX generó otros IDs. El ONNX histórico modifica solo cuatro anotaciones de rango dentro de subgrafos. En la reconstrucción conserva los parámetros y obtiene los mismos IDs que el grafo sin corregir en ORT 1.32.0. El histórico también ejecutó tres repeticiones exitosas en Python ORT 1.28.0. El mismo tensor evaluado produjo la lectura equivocada `| + |` de forma consistente, lo que separa el fallo de ejecución de la calidad del reconocimiento.

SigmaFlow usa ORT Android 1.29.0, dos hilos intraop y un hilo interop, con arena CPU y patrón de memoria deshabilitados. Su adaptador espera una entrada `x` y una primera salida convertible a `LongArray` por lote. Handwriting Lab conserva el plugin y fija en Gradle el artefacto Android ORT **1.32.0** como versión compatible con ambos grafos en la prueba CPU de referencia. La confirmación Android queda pendiente. La evaluación conserva la excepción completa, incluida la pila nativa en `PlatformException.details`, junto con la pila Dart. [Evidencia JSON](../benchmarks/pp-export-runtime.json) · [CSV](../benchmarks/pp-export-runtime.csv).

El decoder original toleraba UTF‑8 inválido y podía puntuar una secuencia sin EOS. Ahora se conservan los IDs, se comprueban las posiciones de los tokens especiales y se distingue una secuencia incompleta de una salida inválida. Se rechazan identificadores desconocidos, UNK, texto vacío, UTF‑8 inválido y repeticiones periódicas de al menos 32 ciclos de 1 a 8 tokens. Este último umbral es una regla experimental explícita. Dart coincidió con el tokenizer Python en cuatro secuencias de prueba y en una secuencia producida por la alternativa. El grafo PP histórico emitió los mismos tres BOS iniciales y un EOS en las inferencias verificadas. [IDs y salidas de referencia](../benchmarks/pp-tokenizer-parity.json).

## TrOCR

[Checkpoint cdc13b093c439bb894fd11d8bbd8d237ed16a257](https://huggingface.co/onnx-community/latex_finetuned-ONNX/tree/cdc13b093c439bb894fd11d8bbd8d237ed16a257). Los hashes completos verificados con los archivos descargados quedan fijados en `ModelBundle` y en el benchmark. El `config.json` tiene SHA‑256 `7821356bec0a906ee8c397998009bba04e27d03c3cfddff61d7991a069b20ca2`. El preprocesador tiene SHA‑256 `96fd208e04b8eb30aace1a1d9188a82fdc0001281f4032788f8e357a52d1a847`. La configuración de generación incluida tiene SHA‑256 `cf20523cd2e721d9abfea5c35d37c298694c8e4cee40850444f1475d4854b2ba`.

- Exportador PyTorch 2.5.1. IR 7 y opset 14 en ambos ONNX FP32. El encoder acepta `pixel_values` FLOAT con ejes declarados simbólicos. Devuelve `last_hidden_state` FLOAT `[batch,577,768]`.
- El decoder acepta `input_ids` INT64 `[batch,secuencia]` y `encoder_hidden_states` FLOAT `[batch,secuencia_encoder,768]`. Devuelve `logits` FLOAT `[batch,secuencia,50265]`. Ni las firmas ni los archivos publicados ofrecen un decoder KV cache. El encoder se ejecuta una sola vez por imagen y sus estados se reutilizan en cada paso.
- Configuración publicada de imagen RGB 384×384, bilineal, escala 1/255 y media/desviación 0.5 por canal. Desde el mismo raster ya a 384×384, la diferencia máxima Python/Flutter fue 5.91e−8 y la media 1.49e−10. La paridad de resize sobre una imagen no cuadrada no fue demostrada para el rasterizador de trazos de la app.
- Configuración de generación BOS 0, PAD 1, inicio del decoder 2, EOS 2 y caché deshabilitada. El límite de 128 tokens es una decisión del laboratorio. El FP32 generó `[2,0,134,2744,134,2]` tres veces. Dart y el tokenizer Python decodificaron `1+1` desde estos mismos IDs. Se conservó generación greedy. El checkpoint no publica una recomendación de beam search.
- El plugin transfiere los logits completos a Dart. La cuantización publicada fue evaluada en CPU como perfil independiente. No se adoptó por la diferencia de salida. Queda pendiente medir decoder incremental, argmax nativo, limitación de transferencia y ajustes de hilos sobre Android con salida paritaria.

### Latencia y memoria medidas

Linux, CPU, ONNX Runtime Python 1.32.0, dos hilos, mismo raster sintético de Flutter, tres inferencias por variante. El P95 por rango más cercano usa solo dos repeticiones calientes. El pico es RSS del proceso Linux completo, incluyendo inspección del grafo. No es PSS de Android.

| Variante | Pesos totales | Carga | Primera | Mediana caliente | P95 caliente | Pico RSS | Lectura |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| FP32 | 1 539 905 349 B | 2947 ms | 1556 ms | 1649 ms | 1667 ms | 2343 MiB | `1+1` |
| INT8 | 388 059 891 B | 684 ms | 1047 ms | 942 ms | 1023 ms | 741 MiB | `\|\rightarrow\|` |

En un raster sintético independiente dibujado en Pillow ambos perfiles produjeron `1+1`. Esas pruebas comprueban ejecución del ONNX y sensibilidad a la entrada. No estiman exactitud sobre manuscritos humanos. No se midieron PSS, memoria tras cierre, arranque de ML Kit ni latencia de la cascada en teléfono. [JSON con fases, hashes y tensores](../benchmarks/trocr-cpu.json) · [CSV con inferencias](../benchmarks/trocr-cpu.csv).

## ML Kit, cascada y puntuación

- El plugin Android fijado a 0.14.2 admite `RecognitionContext` y `WritingArea`. Se expusieron ambos en el runner, con contexto y área opcionales. La variante de timestamps relativos está disponible en el runner y mantiene el orden y los datos originales. Los benchmarks de la app conservan por defecto las coordenadas y timestamps originales. La app pasa todos los candidatos en orden del SDK. El plugin convierte las puntuaciones nulas a cero, por lo que esos números son salidas del motor y no probabilidades comparables entre modelos.
- La implementación de cierre del plugin llama `recognizer.close()` y lo elimina del mapa, pero nunca responde al canal. El runner espera hasta un segundo y registra la falta de confirmación. Todavía falta comprobar liberación real y reapertura en Android.
- La cascada anterior reemplazaba toda la lista inicial con PP al pasar una comprobación sintáctica. Ahora se conservan orden, origen y candidatos iniciales. El disparo usa geometría, ausencia de un candidato válido o interpretaciones distintas del propio ML Kit. PP y TrOCR añaden alternativas y se registran errores y tiempos de las etapas. Si ML Kit no entrega ninguna lectura, la primera alternativa exitosa puede ocupar el primer puesto.
- La exactitud literal mantiene las referencias planas y LaTeX explícitas y el CER. La medida estructural compara ambas representaciones contra la misma estructura de referencia. El parser conserva valores, identificadores, agrupaciones, operadores y orden de operandos. Para integrales, sumatorias y demás sintaxis fuera de la gramática solo se reconoce concordancia literal. El resumen distingue éxito entre procesados y acierto sobre los casos aplicables, incluyendo fallos. El alcance de G22 es la línea completa y las métricas separadas permiten identificar el prefijo textual y la fórmula aislada.
- Quedaron pendientes la comparación de perfiles One Euro, remuestreo, grosor y padding, la inspección del raster en pantalla y las mediciones con muestras físicas independientes. La falta de trazos impide un benchmark del golden set y una comparación de resultados históricos contra resultados recientes.

## Reproducción

Instala Python con `numpy pillow onnx==1.23.2 onnxruntime==1.32.0 tokenizers`. Descarga los ONNX y JSON de la revisión fijada de TrOCR a una carpeta local fuera de Git. Para INT8, usa otra carpeta y conserva el nombre original de origen en tu manifiesto. Renombra sus copias locales a `encoder_model.onnx` y `decoder_model.onnx` para el script. No instales esas copias experimentales en el directorio de la app.

```sh
export LAB_PARITY_DIRECTORY=/tmp/lab-paridad
export LAB_TROCR_BUNDLE=/ruta/al/checkpoint-fp32
flutter test test/reference_parity_test.dart
python tools/reference.py trocr /tmp/lab-paridad/flutter.png /tmp/lab-fp32 \
  --bundle "$LAB_TROCR_BUNDLE" --tensor /tmp/lab-paridad/trocr.f32
python tools/reference.py pp-official-preprocess /tmp/lab-paridad/flutter.png \
  /tmp/lab-pp-oficial --tensor /tmp/lab-paridad/pp.f32
LAB_TROCR_CPU_REPORT=/tmp/lab-fp32/report.json flutter test
```

Para reconstruir el tokenizer de PP, descarga `config.json` de la revisión Paddle fijada, y usa `python tools/pp_tokenizer.py config.json tokenizer.json --parity pp-tokenizer-parity.json`. Define `LAB_PP_TOKENIZER` y `LAB_PP_TOKENIZER_REPORT` como las rutas a los dos archivos de salida para ejecutar la prueba Dart correspondiente.

La exportación sin corregir se reprodujo con PaddlePaddle 3.3.1 y Paddle2ONNX 2.1.0. Descarga `inference.json` y `inference.pdiparams` de la revisión Paddle fijada y conserva este modelo en una carpeta separada.

```sh
paddle2onnx --model_dir /ruta/al/paddle --model_filename inference.json \
  --params_filename inference.pdiparams --save_file /ruta/alternativa/model.onnx \
  --opset_version 18 --optimize_tool None --enable_onnx_checker True
python tools/pp_paddle_reference.py /ruta/al/paddle /tmp/lab-pp-oficial/input.npy \
  tokenizer.json /tmp/pp-paddle.json
python tools/reference.py pp-onnx /tmp/lab-paridad/flutter.png /tmp/pp-ort \
  --bundle /ruta/alternativa
```

En Paddle se deshabilitó oneDNN. Con la configuración por defecto, el predictor 3.3.1 falló en su operador `onednn_op.scale` dentro de `if_instruction` y `while_instruction`. Para la prueba de ORT usa el mismo ONNX en entornos con 1.28.0, 1.29.0 y 1.32.0.

Para recrear el binario histórico exacto instala `onnx` y ejecuta
`python tools/pp_historical_export.py /ruta/alternativa/model.onnx /ruta/historica/model.onnx`.
El script exige la huella del archivo de entrada, corrige solo metadatos de forma y
publica el archivo cuando su hash coincide con el histórico. El comando
`pp-onnx` acepta `--feed-tensor /tmp/lab-paridad/pp-paddle.f32` para ejecutar el
tensor de Flutter. También acepta `pp.f32` para reproducir la entrada original.
El script de referencia guarda el reporte aun cuando ORT lanza una excepción.

Con un Galaxy autorizado, la exportación de la app existente es el primer método para recuperar los trazos. Si la app existente es depurable, `adb exec-out run-as dev.handwriting.handwriting_lab cat files/captures.json > captures-original.json` permite una copia en lectura antes de cualquier instalación. Conserva los binarios y las firmas que ya tenga la instalación. Una actualización `adb install -r` exige una firma compatible. El benchmark del teléfono y su logcat quedan pendientes.
