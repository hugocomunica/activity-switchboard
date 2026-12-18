<img src="docs/icon.png" width="128" alt="">

# Centralita de Actividad

[English](README.md) · **Español**

[![Descargas](https://img.shields.io/github/downloads/hugocomunica/activity-switchboard/total?label=descargas&color=30D158)](https://github.com/hugocomunica/activity-switchboard/releases) [![Invítanos a un café](https://img.shields.io/badge/inv%C3%ADtanos%20a%20un%20caf%C3%A9-PayPal-FFD60A?logo=paypal&logoColor=black)](https://paypal.me/activityswitchboard) [![Ko-fi](https://img.shields.io/badge/Ko--fi-support-FF5E5B?logo=kofi&logoColor=white)](https://ko-fi.com/hugocomunica)

Un monitor de sistema muy ligero para la barra de menús de macOS, para Macs con chip de Apple o Intel. Enseña CPU, memoria y temperatura de un vistazo, ayuda a cerrar lo que no usas y permite elegir la velocidad del ventilador.

**Chip de Apple** (MacBook Pro)

![Las pestañas Monitor, Apps, Ventilador y Batería en un MacBook Pro con chip de Apple](docs/apple-silicon-es.png)

**Intel** (Mac Pro)

![Las pestañas Monitor, Apps y Ventilador en un Mac Intel con 24 hilos, una tarjeta AMD y seis ventiladores](docs/intel-es.png)

*Las cifras y los nombres de las apps de las imágenes son de ejemplo.*

<p align="center">
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo-1.5-es.mp4"><img src="docs/demo-1.5-es.gif" width="270" alt="Versión 1.5: la última hora de tu Mac y una barra de menús a tu gusto"></a>
  &nbsp;&nbsp;
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo-es.mp4"><img src="docs/demo-es.gif" width="320" alt="Demostración corta: la barra de menús, las pestañas Monitor y Apps y la barra del ventilador"></a><br>
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo-es.mp4">Descargar el vídeo con sonido (25 s)</a> · <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo-1.5-es.mp4">Lo nuevo de la 1.5, con sonido (13 s)</a>
</p>

## Privacidad

**Tu privacidad va ante todo. Esta app no recopila ni un kilobyte sobre ti.** No tenemos ningún interés en saber quién eres ni qué haces con tu Mac.

- Sin analíticas, sin contadores de uso, sin anuncios y sin cuenta.
- Todo lo que lee (apps, procesos, temperaturas, velocidad de la red) se queda en tu Mac y solo sirve para enseñártelo.
- Su única conexión es una pregunta a GitHub: ¿cuál es la última versión? La hace al abrir el panel, como mucho una vez al día, para poder enseñarte el enlace «Actualizar». No descarga ni instala nada por su cuenta. Puedes desactivarla en el engranaje, dentro de **Configuración**, con **Buscar versiones nuevas**.
- Como con cualquier página web, GitHub ve tu dirección IP. La consulta solo lleva el nombre de la app. Hasta la versión 1.3.0, macOS añadía también la versión de la app, la del sistema y tu idioma. Nunca ha incluido nada sobre tus apps ni sobre cómo usas el Mac, y nada de esto nos llega a nosotros.

La app también lo explica: abre el engranaje y elige **Privacidad**.

El botón **Invítanos a un café** de Configuración solo abre PayPal en tu navegador. También puedes apoyar el proyecto en [Ko-fi](https://ko-fi.com/hugocomunica).

No hace falta que te fíes de nuestra palabra: el código es abierto y la única conexión está en [`Updates.swift`](Sources/ActivitySwitchboard/Updates.swift).

## Qué hace

- **Barra de menús:** barras de CPU por núcleo, RAM y temperatura del chip. Cada cifra se pone amarilla si es alta y roja si es muy alta, y puedes quitar el color a cada una.
- **Monitor:** CPU separada en usuario y sistema, memoria (usada, comprimida y en disco), disco, carga por núcleo, tarjeta gráfica (uso, memoria, temperatura y, si el controlador la da, frecuencia), temperaturas, tráfico de red y los seis procesos que más consumen.
- **Apps:** apps abiertas, programas en segundo plano, apps sin usar desde hace más de 30 minutos y elementos de arranque, con totales de CPU y RAM. No cierra nada sin preguntar antes.
- **Ventilador:** Automático (por defecto) o Manual con una barra, siempre dentro de los límites que indica el Mac. Si el Mac tiene varios ventiladores, una velocidad para todos o una para cada uno.
- **Batería:** en los portátiles, carga, salud respecto a su capacidad original, ciclos de carga, temperatura y potencia.
- **Actualizaciones:** la versión está al pie del panel y se convierte en un enlace para actualizar cuando hay una nueva. No descarga nada por su cuenta.
- **Ligera:** unos 15 MB de memoria y un 0,4 % de un núcleo con el panel cerrado, medido en un M2, y 5 MB y un 0,1 % en los dos Mac Intel probados. Con el panel abierto usa unos 30 MB (de 11 a 14 MB en Intel); un minuto después de cerrarlo, la app se reinicia sola en segundo plano para devolver esa memoria.
- **Idiomas:** español, inglés, francés, alemán, italiano, portugués, chino (simplificado y tradicional) y ruso. Sigue el idioma del Mac.

## Qué cambia en la 1.5

- Al pulsar el círculo de CPU o de Memoria sale la última hora, con su pico. Se guarda solo en memoria, nunca en el disco.
- Configuración: qué sale en la barra de menús y en qué orden, los límites del amarillo y el rojo con marcadores que se arrastran, las filas de Lo que más consume, cada cuánto se actualiza (1, 2 o 5 s) y °C o °F.
- La app también está en ruso.
- Un botón **Invítanos a un café**. La app es gratis y lo seguirá siendo.

## Qué cambia en la 1.4

- Colores en la barra de menús: blanco si es normal, amarillo si es alto y rojo si es muy alto. Se pueden quitar por separado en CPU, memoria y temperatura.
- Pestaña nueva de batería en los portátiles, con la misma salud que indica Ajustes del Sistema en el Mac probado.
- Pantalla nueva de Configuración en el engranaje, con las opciones que antes estaban en el menú.

## Qué cambia en la 1.3.1

- Pantalla nueva de privacidad en el engranaje.
- La búsqueda de versiones nuevas se puede desactivar en el engranaje, y ya no envía la versión de la app, la del sistema ni tu idioma.

## Qué cambia en la 1.3

- Funciona también en Macs con Intel, y desde macOS 12 Monterey. La descarga es la misma para todos.
- Control de los ventiladores en Intel, con el nombre que les da cada Mac. Si son muy distintos, como en un Mac Pro, la barra común va en porcentaje.
- Apartado nuevo de la gráfica: tarjeta, uso, memoria y temperatura.
- Al abrir la app otra vez sale el panel, para cuando la barra de menús está llena y macOS esconde el icono.

## Qué cambia en la 1.2

- Detecta el modelo de Mac, cuántos ventiladores tiene y los sensores de temperatura de cada generación de chip.
- Macs con varios ventiladores: una velocidad para todos o una para cada uno, con su nombre (izquierdo y derecho en un MacBook Pro).
- La pestaña Ventilador no aparece en los Macs que no tienen.
- Número de versión y aviso de actualización al pie del panel.
- El componente del ventilador es nuevo, así que la app pide instalarlo otra vez la próxima vez que elijas Manual.

El control del ventilador solo se ha probado en un MacBook Pro 13" M2. Lo demás se ha probado con Macs simulados.

## Qué cambia en la 1.1

Mucho más ligera con el panel cerrado, medido a la vez en un M2:

| | 1.0 | 1.1 |
|---|---|---|
| Memoria después de usar el panel | 24 MB | 13 MB |
| Procesador (un núcleo) | 0,5 % | 0,2 % |

## Compatibilidad

Necesita macOS 12 Monterey o posterior, con chip de Apple o Intel.

| Mac | Monitor y Apps | Ventilador |
|---|---|---|
| MacBook Pro 13" M2 | Probado | Probado |
| Otros M1 y M2 con ventilador | Debería funcionar | Probable, sin probar |
| M3 y posteriores | Debería funcionar | Experimental, solo probado en simulación |
| MacBook Air con chip de Apple | Debería funcionar | No tiene ventilador |
| Mac Pro (5,1) de 2010-2012, macOS 12 | Probado | Probado |
| MacBook Air (7,2) de 2015-2017, macOS 12 | Probado | Probado |
| Otros Mac con Intel | Debería funcionar | Experimental, sin probar |

Si la pruebas en otro modelo, [abre un issue](https://github.com/hugocomunica/activity-switchboard/issues/new/choose) y cuenta qué tal.

## Instalar

Con [Homebrew](https://brew.sh):

```bash
brew install --cask hugocomunica/tap/activity-switchboard
```

Después sigue los pasos 3 y 4. O hazlo a mano:

1. Descarga el `.dmg` de la [última versión](https://github.com/hugocomunica/activity-switchboard/releases/latest).
2. Ábrelo y arrastra la app a Aplicaciones.
3. Abre la app. macOS la bloqueará la primera vez, porque no está notarizada por Apple (hace falta una cuenta de desarrollador de pago).
4. Ve a **Ajustes del Sistema > Privacidad y seguridad**, baja y pulsa **Abrir igualmente**. En macOS 12 está en **Preferencias del Sistema > Seguridad y privacidad > General**. Solo hace falta una vez.

La app está en la barra de menús, no en el Dock. Fuera del español se llama **Activity Switchboard**. Si prefieres no fiarte de una descarga, compílala tú:

## Compilar desde el código

Hacen falta las Command Line Tools de Xcode (`xcode-select --install`). No hace falta Xcode.

```bash
git clone https://github.com/hugocomunica/activity-switchboard.git
cd activity-switchboard
./build.sh
open "Activity Switchboard.app"
```

Para que se abra con el Mac, muévela a Aplicaciones y activa "Abrir al iniciar sesión" en el engranaje, dentro de Configuración.

## Sobre el control del ventilador

> **Úsalo bajo tu responsabilidad.** Con el ventilador demasiado lento, el chip se calienta más.

Leer la velocidad no necesita permisos. Cambiarla sí, así que la primera vez que eliges Manual la app ofrece instalar un pequeño componente que funciona como root ([`main.c`](Sources/FanHelper/main.c), lo instala [`fan-helper.sh`](Resources/fan-helper.sh)). La contraseña la pide macOS y la app nunca la ve. El componente se quita desde el engranaje.

Solo acepta órdenes del ventilador, y solo del usuario que lo instaló. Vuelve a automático cuando:

- cierras la app, o la app deja de responder durante 20 segundos;
- la temperatura media de CPU o GPU pasa de 100 °C unos segundos, o llega a 105 °C (salvo con el ventilador casi al máximo). En Intel mira el sensor más caliente, y el Mac Pro tiene límites más bajos: 85 °C en los procesadores, 95 °C en el chipset y 90 °C en la fuente de alimentación;
- no puede leer la temperatura, o macOS recupera el control una y otra vez.

Si cambias `main.c`, sube `VERSION` ahí y `version` en `Fan.swift` para que la app pida reinstalarlo.

## Traducciones

Los textos están en `Resources/<idioma>.lproj/Localizable.strings` y la clave es el texto en inglés. Para añadir un idioma, copia `en.lproj`, traduce la parte derecha y ejecuta `./build.sh`. Las traducciones están hechas con IA, así que las correcciones son bienvenidas.

## Autoría

Creada por [Hugo Alfaro](https://github.com/hugocomunica), desarrollada con [Claude](https://claude.com/claude-code).

## Licencia

[MIT](LICENSE)
