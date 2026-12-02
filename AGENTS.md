# Handwriting Lab

Este proyecto es un banco de pruebas Android independiente. Mantén aislado el
repositorio principal del que proceden las capturas de referencia. No leas,
copies, importes ni modifiques su código, rutas, paquetes, parser, unidades,
keystore o credenciales. No entrenes modelos. Mantén fuera del repositorio
pesos, datasets y binarios ONNX.

Conserva coordenadas, presión, tiempos en microsegundos y tipo de puntero.
Evalúa el mismo lote de trazos originales con todos los modelos seleccionados.
Evita añadir un parser matemático, cálculo de unidades, pasos, cuentas o
sincronización. La cascada solo usa delimitadores, caracteres y geometría de tinta.

Mide Top-1 y Top-5 contra la referencia del formato de salida. ExpRate es el
porcentaje de Top-1 exactos y CER es la distancia de edición en caracteres
dividida por la longitud de la referencia. Excluye las filas sin referencia,
captura o inferencia. Nunca inventes cifras ni uses mocks como evidencia de
rendimiento. Valida con flutter analyze, flutter test y flutter build apk --debug.
