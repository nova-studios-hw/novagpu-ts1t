# Etapa 17 — plan limitado de pulido visual y pose.hex

**Estado: prevista, NO ejecutada.** El producto público se llama **NovaGPU TS1T 1.0**. «Etapa 17» es una referencia interna de desarrollo, no forma parte del nombre público.

## Alcance acordado

En la etapa 17 **sólo se pulirán algunos detalles visuales y se cambiará pose.hex** para mejorar el ángulo de vista y encuadre del cubo, evitando que la superficie celeste lo tape de forma problemática. **No se añadirá control con los tres interruptores**, ni se incorporará una cámara controlable en tiempo real, ni una nueva tecnología como parte de esta etapa. No se promete aumento de FPS.

El archivo de referencia tiene **256 poses de 896 bits**: 16 números FP32 de matriz MVP en bits [511:0] y 8 vértices de colisión, XYZ signed16, en bits [895:512]. Hay que mantener coherentes matriz, geometría del cubo y triángulos de sombra. Un cambio de pose no debe confundir una variación de vista con un defecto de Z, clipping u orden de superficies: la causa de la gran superficie celeste todavía debe comprobarse.

## Comprobaciones a realizar cuando se ejecute

- Verificar exactamente 256 registros del mismo ancho y formato, sin errores de lectura de ROM.
- Comparar varios ángulos, al menos una pose con caras de canto, máscara TTU y posición del suelo.
- Mantener resolución interna 640×480, salida 1280×720 con imagen 960×720 centrada y polaridades RGB/DE/HS/VS.
- Comprobar no perder píxeles ni escribir en banco frontal tras dos o más intercambios VS.
- Reejecutar TimeQuest en el mismo Cyclone 10 LP a 74,25 MHz sobre el bitstream generado, pues el contenido de ROM puede modificar el Fitter.
- Medir por separado ciclos por pose y frecuencia de cuadros realmente nuevos. La tasa 60 Hz del vídeo no certifica 60 FPS de render.

**Nota:** cambiar pose.hex que inicializa una ROM significa **compilar y volver a programar** para sustituir esos valores en la FPGA remota, aunque RTL, QSF y SDC permanezcan iguales.

**Ninguna comprobación de este plan se declara aprobada hasta ejecutarla.** Ver dossier técnico: docs/NOVAGPU_1_0_DOSSIER_TECNICO.md.
