<img src="docs/icon.png" width="128" alt="">

# Centralita de Actividad

[English](README.md) · **Español**

Un monitor de sistema muy ligero para la barra de menús de macOS, para Macs con chip de Apple. Enseña CPU, memoria y temperatura de un vistazo, ayuda a cerrar lo que no usas y permite elegir la velocidad del ventilador.

![Las pestañas Monitor, Apps y Ventilador](docs/screenshot-es.png)

<p align="center"><img src="docs/several-fans-es.png" width="440" alt="Dos ventiladores con una velocidad distinta para cada uno"></p>

*En los Macs con varios ventiladores puedes poner una velocidad para todos o una para cada uno (experimental: solo probado en simulación). Los nombres de las apps y las lecturas del ventilador de las capturas son de ejemplo.*

<p align="center">
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo.mp4"><img src="docs/demo.gif" width="320" alt="Demostración corta: la barra de menús, las pestañas Monitor y Apps y la barra del ventilador"></a><br>
  <a href="https://github.com/hugocomunica/activity-switchboard/raw/main/docs/promo.mp4">Descargar el vídeo con sonido (25 s, en inglés)</a>
</p>

## Qué hace

- **Barra de menús:** barras de CPU por núcleo, RAM y temperatura del chip.
- **Monitor:** CPU separada en usuario y sistema, memoria (usada, comprimida y en disco), disco, carga por núcleo, temperaturas, tráfico de red y los seis procesos que más consumen.
- **Apps:** apps abiertas, programas en segundo plano, apps sin usar desde hace más de 30 minutos y elementos de arranque, con totales de CPU y RAM. No cierra nada sin preguntar antes.
- **Ventilador:** Automático (por defecto) o Manual con una barra, siempre dentro de los límites que indica el Mac. Si el Mac tiene varios ventiladores, una velocidad para todos o una para cada uno.
- **Actualizaciones:** la versión está al pie del panel y se convierte en un enlace para actualizar cuando hay una nueva. No descarga nada por su cuenta.
- **Ligera:** unos 13 MB de memoria y un 0,2 % de un núcleo con el panel cerrado, medido en un M2. Con el panel abierto usa unos 25 MB; un minuto después de cerrarlo, la app se reinicia sola en segundo plano para devolver esa memoria.
- **Idiomas:** español, inglés, francés, alemán, italiano, portugués y chino (simplificado y tradicional). Sigue el idioma del Mac.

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

Necesita un chip de Apple y macOS 13 o posterior. No funciona en Macs con Intel.

| Mac | Monitor y Apps | Ventilador |
|---|---|---|
| MacBook Pro 13" M2 | Probado | Probado |
| Otros M1 y M2 con ventilador | Debería funcionar | Probable, sin probar |
| M3 y posteriores | Debería funcionar | Experimental, solo probado en simulación |
| MacBook Air | Debería funcionar | No tiene ventilador |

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
4. Ve a **Ajustes del Sistema > Privacidad y seguridad**, baja y pulsa **Abrir igualmente**. Solo hace falta una vez.

La app está en la barra de menús, no en el Dock. Fuera del español se llama **Activity Switchboard**. Si prefieres no fiarte de una descarga, compílala tú:

## Compilar desde el código

Hacen falta las Command Line Tools de Xcode (`xcode-select --install`). No hace falta Xcode.

```bash
git clone https://github.com/hugocomunica/activity-switchboard.git
cd activity-switchboard
./build.sh
open "Activity Switchboard.app"
```

Para que se abra con el Mac, muévela a Aplicaciones y activa "Abrir al iniciar sesión" desde el engranaje.

## Sobre el control del ventilador

> **Úsalo bajo tu responsabilidad.** Con el ventilador demasiado lento, el chip se calienta más.

Leer la velocidad no necesita permisos. Cambiarla sí, así que la primera vez que eliges Manual la app ofrece instalar un pequeño componente que funciona como root ([`main.c`](Sources/FanHelper/main.c), lo instala [`fan-helper.sh`](Resources/fan-helper.sh)). La contraseña la pide macOS y la app nunca la ve. El componente se quita desde el engranaje.

Solo acepta órdenes del ventilador, y solo del usuario que lo instaló. Vuelve a automático cuando:

- cierras la app, o la app deja de responder durante 20 segundos;
- la temperatura media de CPU o GPU pasa de 100 °C unos segundos, o llega a 105 °C (salvo con el ventilador casi al máximo);
- no puede leer la temperatura, o macOS recupera el control una y otra vez.

Si cambias `main.c`, sube `VERSION` ahí y `version` en `Fan.swift` para que la app pida reinstalarlo.

## Uso de internet

Al abrir el panel, como mucho una vez al día, la app pregunta a GitHub cuál es la última versión. No envía ningún dato tuyo ni de tu Mac. Es su única conexión.

## Traducciones

Los textos están en `Resources/<idioma>.lproj/Localizable.strings` y la clave es el texto en inglés. Para añadir un idioma, copia `en.lproj`, traduce la parte derecha y ejecuta `./build.sh`. Las traducciones están hechas con IA, así que las correcciones son bienvenidas.

## Autoría

Creada por [Hugo Alfaro](https://github.com/hugocomunica), desarrollada con [Claude](https://claude.com/claude-code).

## Licencia

[MIT](LICENSE)
