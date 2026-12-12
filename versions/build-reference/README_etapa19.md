# NovaGPU TS1T, etapa 19



El proyecto de Quartus es `lab/lane.qpf`. La base es la copia de etapa 18 `cierre_drain`. El dispositivo es 10CL120ZF484I8G. La entrada de vídeo de la placa aporta el reloj de 74,25 MHz y las referencias de sincronismo. El proyecto usa dos imágenes internas de 640 x 480 y muestra la región de 4:3 centrada en 1280 x 720, con 160 columnas negras a cada lado.



## Prueba en FPGA Vision



1. Selecciona **C 10 Video** en FPGA Vision Lab. Carga el `.sof` de esta compilación en la placa Cyclone 10 LP. Usa una entrada 720p estable. Al arrancar se presenta el cubo giratorio de la ROM.

2. Carga `driver/cubo.png` como imagen de **entrada de vídeo** a tamaño original. Sus barras codifican comandos. La imagen visible de salida se genera en la FPGA. El cubo del driver tiene una pose fija a 24 grados y textura de damero. Vuelve a una entrada normal y restablece la placa para regresar al cubo animado.

3. Guarda una captura del cubo, del suelo y de la sombra. El primer LED de estado interno (bit 0) indica que hay imagen. El bit 1 indica 60 presentaciones nuevas en los últimos 60 sincronismos. El bit 2 indica fallo del renderizador. La orientación física de los LED depende del panel.

4. Observa el HUD durante al menos diez ventanas. Cuenta las presentaciones terminadas en cada ventana de 60 sincronismos. Una escena estática puede volver a renderizarse con idéntico contenido. Para validar 60 FPS de animación usa el cubo de ROM, verifica la cadencia física de entrada y comprueba que cambia de pose. El vídeo del navegador puede tener una cadencia propia.



## Driver de usuario



`driver/novagl.h` publica la API C, `novagl.c` guarda el estado del contexto y `demo.c` es una aplicación que llama a esa API. El modelo de distribución es enlace con la aplicación. El controlador funciona en espacio de usuario y produce datos para una placa sin conexión PCIe. El laboratorio recibe la lista de dibujo dentro de una imagen PNG sin pérdidas.



Desde un **Developer Command Prompt** de Visual Studio ejecuta `tests\build_driver.cmd`. Produce la demo, ejecuta pruebas de errores y reconstruye el PNG. También se puede construir el ejemplo en un compilador C con biblioteca matemática, por ejemplo `cc driver/novagl.c driver/demo.c -lm -o demo`, y convertir el paquete con `python driver/image.py escena.bin cubo.png`.



El subconjunto de función fija incluye triángulos y quads en modo inmediato, color RGB plano, coordenadas de textura, carga RGB de 16 x 16, matrices modelview y proyección, pila, traslación, rotación, escala, frustum y proyección ortográfica. Se admite una proyección y una configuración de textura por lista. El driver transforma modelview afín y entrega XYZ en FP32. NEON aplica la proyección en hardware. El color plano procede del último vértice de la primitiva. Los quads se dividen por la diagonal 0 a 2. Los UV se cuantizan a ocho bits fraccionales y repiten por unidad, con las limitaciones de interpolación al cruzar una costura. Textura de un nivel, filtro más cercano y profundidad LESS. Las variantes de API soportadas y los tipos aceptados están definidos en el encabezado y en las comprobaciones de `novagl.c`. Un error de API se consulta con `glGetError`; el exportador devuelve cero si no puede representar la escena.



Los nombres de funciones siguen un subconjunto de OpenGL 1.1. La aplicación de prueba usa nuestra biblioteca. Compatibilidad binaria con aplicaciones del sistema, conformidad integral, WGL/GLX, blending, iluminación OpenGL, listas de visualización y arreglos de vértices quedan fuera del perfil de esta entrega. Las extensiones `novaMaterial` y `novaExposure` controlan los materiales de sombras y los tres canales del posprocesado.



## Protocolo del laboratorio



Una escena ocupa 1.536 bytes, 24 filas de 512 bits. Se emiten los bits del más significativo al menos significativo en celdas de dos píxeles horizontales. Cada fila se repite cuatro líneas. Se toma el canal rojo en la tercera línea y el segundo píxel de cada celda. El primer píxel activo de la imagen es (0,0). La codificación requiere una fuente sin recorte, bordes ni reescalado.



| Filas | Contenido |

|---|---|

| 0 | Proyección 4 x 4 FP32 en orden de filas, elemento 0 en bits 31 a 0 |

| 1 a 14 | Un triángulo por fila. Bits 287 a 0 contienen 9 FP32, 303 a 288 el RGB565, 447 a 304 la geometría TTU en unidades de 1/64, 448 el indicador de suelo, 451 a 449 la exposición y 511 a 464 los seis UV |

| 15 a 22 | 256 texeles RGB565. Los 16 bits bajos de cada fila son el primer texel |

| 23 | Magic NGP1 de 32 bits, control de 32 bits con los dos conteos en el byte bajo, CRC de 32 bits y relleno |



El CRC se inicializa a FFFFFFFF, polinomio 04C11DB7, MSB primero, sin reflexión ni XOR final. Cubre las primeras 23 filas y los primeros ocho bytes de la última. Dos bancos separan la recepción y el dibujo. Un paquete válido queda pendiente hasta POSE. Un paquete parcial o con CRC incorrecto conserva la escena activa. El mismo paquete enviado otra vez vuelve a describir la misma escena. Hay capacidad para una escena pendiente. El protocolo de imagen es unidireccional. Un host con una fuente de vídeo programable puede transmitir distintas escenas. La demo PNG suministra una sola.



El máximo de entrada son 14 triángulos, hasta 12 emisores de sombra, ordenados primero por el driver. Tras el recorte hay 24 entradas en el binner. Un recorte que multiplique mucho los triángulos puede desbordarlo. La demo cabe en esos límites. Las coordenadas de emisores están acotadas para evitar overflow y la TTU requiere altura cuantizada entre -76 y 307. Se conserva la dirección de luz y la región de suelo de la escena de referencia. Proyecciones arbitrarias requieren recalibrar la correspondencia pantalla-suelo antes de usar esa sombra.



## Qué hace cada unidad



| Unidad | Función en el camino activo |

|---|---|

| TMU, Token Matching Unit | Asocia el token de vértices y el de material por etiqueta de cara. Una colisión de conjunto aplica contrapresión. Las entradas caducan tras visitas del escáner. |

| Shader cluster | Emite la operación de material de la cara. El cálculo de matrices del renderizador lo realiza la unidad NEON FP32. |

| NEON | La unidad FP32 compartida transforma los vértices, con recorte homogéneo y división de perspectiva posteriores. En la exportación de cada medio tile el bloque SIMD procesa 128 RGB565 con sesgo saturado configurable por canal. Cero conserva el color. |

| TTU y BVH | La TTU de visibilidad prueba aristas proyectadas para luz direccional (1,3,-1). La jerarquía de dos hojas descarta rangos que ningún triángulo puede sombrear. La búsqueda termina al primer bloqueo. |

| GIA | Compara la observación con la predicción de velocidad constante, registra el error antes de evaluar confianza y elige el orden de las dos mitades de la rejilla. Procesa el mismo número de muestras. |

| AFA y presupuesto | AFA aporta un desplazamiento pequeño de muestreo a partir de una tabla de onda. El controlador de presupuesto regula la admisión de rayos. |

| MPE y NEXUS | El MPE anticipa una coordenada de rayo según el stride observado. NEXUS es la caché de lectura de 16 líneas entre MPE y la ROM. Un acierto evita una solicitud a la memoria siguiente. |

| MVU | Combina bloques 8 x 8 de máscaras consecutivas en el cubo de ROM. Para escenas externas sin información fiable de correspondencia temporal usa la máscara de la escena actual en ambas entradas. |

| Filtro de sombra | Reconstruye una decisión por píxel en el rectángulo 512 x 64 con interpolación bilineal y umbral ordenado 4 x 4. Lee 1.024 muestras originales. Necesita 32.768 bits de almacenamiento fino. La máscara queda lista antes del dibujo del suelo. |

| Raster y Z | Divide la pantalla en 40 x 30 tiles de 16 x 16. Recorta, proyecta, calcula cobertura y UV, compara profundidad y compone textura, material y sombra. DRAIN espera los fragmentos pendientes. |

| PVA y presentación | Una tabla aplica la curva de color antes de la cuantización a 4 bits del framebuffer. Se escribe en el banco trasero. La presentación espera VS y el vaciado de las escrituras. El HUD usa intercambios reales del buffer. |



## Portabilidad y transporte de host



El proyecto físico usa `lane`, la asignación de pines de la placa y su interfaz RGB paralela de vídeo. La transmisión eléctrica a través del conector del laboratorio depende de la placa. El top portable `novagpu` incluye esclavo AXI4-Lite, MMIO, salida de vídeo por stream y temporizador VGA. Se puede sintetizar con `OUTPUT_720P=0` para 640 x 480 y reloj de píxel de 25,175 MHz. El reloj del renderizador puede permanecer a 74,25 MHz. Requiere reloj, memoria, pines y DAC o transmisor específicos de la placa. En ese top alternativo la implementación de la TTU y la ruta de memoria difieren de las del top del laboratorio.



AXI4-Lite permite conectar un endpoint PCIe externo con master AXI. El test portable escribe registros, consulta la TTU y entrega geometría. El bitstream Cyclone 10 LP para FPGA Vision emplea el transporte por imagen. El proyecto no incluye endpoint físico PCIe, DMA ni controlador de kernel. Tampoco se verificó en una segunda familia FPGA.



## Cierre de timing y comprobaciones



El SDC de la base exige un período de 13,468 ns con los retardos de E/S del laboratorio. Se conserva el reloj generado de salida. La primera revisión abarcó la ruta ROM/GIA, respuesta de la TMU, estabilidad en valid/ready y límites del buffer. La segunda siguió el paquete hasta los texeles y los vértices, los ciclos de lectura de RAM, el alineamiento de la sombra con la profundidad y el intercambio en blanco vertical. `resultados` contiene la evidencia de ejecución que acompaña a la entrega.



Los tiempos de simulación usan ciclos del renderizador. El presupuesto nominal a 60 Hz es 1.237.500 ciclos por imagen. El rendimiento físico se mide en la placa. El informe de TimeQuest y la simulación responden a preguntas distintas.


## Referencias y reproducción

El alcance de la biblioteca se compara con la [especificación OpenGL 1.1 de Khronos](https://registry.khronos.org/OpenGL/specs/gl/glspec11.pdf), en particular las secciones 2.6, 2.10 y 3.8. La copia de trabajo usa el código del proyecto y sus pruebas locales.

El procedimiento de placa corresponde al [laboratorio C 10 Video](https://fpga-vision-lab.h-brs.de/weblab/labs/C%2010%20FPGA%20experiments/C%2010%20Video/). Para repetir la verificación, ejecuta el programa de construcción del driver, `python tests/audit.py` y `tests/regression.ps1` con Icarus Verilog en PATH. El flujo de Quartus se ejecuta en `lab` con `quartus_sh --flow compile lane`. La verificación del paquete usa `python tests/validar_entrega.py` después del flujo completo.

## Resultados de simulación antes de Quartus

La escena externa completa terminó en 916.069 ciclos de render, con 14 triángulos, 12 emisores en TTU, 256 texeles, 307.200 escrituras y 85.144 píxeles distintos del color de borrado en la salida del tile. Hubo 4.309 fragmentos cubiertos del receptor marcados en sombra antes de resolver Z. La prueba también comprueba el fondo de la esquina superior en el framebuffer. Los registros de la prueba están en `resultados/cadence.log`. El enlace completo con primer envío está en `resultados/ingress.log`.

La regresión de dos poses del cubo interno midió 980.702 y 846.317 ciclos y 307.200 escrituras únicas por imagen. Se ejecutó antes del último ajuste de exposición de la escena externa. La prueba final atravesó también el arranque por ROM y el intercambio de banco al activar la escena externa. Una versión de prueba que emitía un solo VS al entrar en PRESENT agotó su plazo. La prueba definitiva reproduce pulsos periódicos y permite completar el vaciado de escrituras antes de la presentación.

## Ajuste de recursos del 10CL120

El primer Fitter pidió 8.511 LAB de los 7.443 disponibles. El informe por entidad atribuía 33.848 registros al enlace de escenas. Se separó el puerto síncrono de memoria de los resets y de la máquina de estados, se acotaron las direcciones del almacén de triángulos y se implementaron cuatro puertos de lectura de cobertura mediante cuatro copias pequeñas de RAM. Todas reciben la misma escritura. La lectura de una escena se dirige al banco frontal y la escritura al trasero. En el binner las fases de carga y lectura son excluyentes. En el filtro se escribe durante MVU y se lee en la fase de reconstrucción. Estas condiciones permiten inferir las RAM con lectura síncrona y sin lógica adicional de reenvío de escrituras.

La segunda síntesis estimó 97.151 elementos lógicos frente a 179.127 antes del cambio. Los resultados definitivos de ocupación corresponden al informe del Fitter. El test de integración volvió a medir 916.069 ciclos, 85.144 píxeles distintos del borrado y 4.309 fragmentos sombreados con esta revisión.
