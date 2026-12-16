# 🇵🇪 ☀️ SOL PERÚ

### 💳 VALIDADOR INTELIGENTE DE PAGOS DIGITALES

![Android](https://img.shields.io/badge/ANDROID-APLICACIÓN-3DDC84?style=for-the-badge&logo=android&logoColor=white)
![Firebase](https://img.shields.io/badge/FIREBASE-CLOUD-FFCA28?style=for-the-badge&logo=firebase&logoColor=black)
![Perú](https://img.shields.io/badge/PAÍS-PERÚ-DC2626?style=for-the-badge)
![Grupo Salazar](https://img.shields.io/badge/DESARROLLADO_POR-GRUPO_SALAZAR-2563EB?style=for-the-badge)

> 🚀 **Controla tus cobros. Automatiza tus pagos. Administra tu negocio.**

---

# 📲 DESCARGA SOL PERÚ

<p align="center">

### ☀️ ¡LLEVA SOL PERÚ EN TU CELULAR!

**Descarga la aplicación y comienza a controlar tus pagos digitales.**

[![DESCARGAR APK](https://img.shields.io/badge/⬇️_DESCARGAR_SOL_PERÚ-APK_v1.2.1-16A34A?style=for-the-badge&logo=android&logoColor=white)](https://github.com/aldosalazar2025-oss/SOL-PERU-APK/releases/download/1.2.1/app.sol.peru.apk)

**📦 Versión 1.2.1 | 📱 Android | 🇵🇪 Perú**

</p>

---

## 🌟 ¿QUÉ ES SOL PERÚ?

**SolPerú** es una aplicación Android diseñada para facilitar la administración y validación de pagos digitales en negocios, tiendas y establecimientos comerciales.

Detecta las notificaciones de pago de **Yape, Plin y aplicaciones bancarias compatibles**, procesa la información y sincroniza los cobros con la nube para que el dueño y sus trabajadores puedan consultarlos en tiempo real.

---

## ✨ CARACTERÍSTICAS PRINCIPALES

| 🚀 Funcionalidad | 📝 Descripción |
|:---|:---|
| 💰 Validación automática | Detecta y procesa notificaciones de pagos recibidos. |
| ☁️ Sincronización | Envía los cobros validados a Firebase Firestore. |
| 🔊 Anuncio por voz | Anuncia automáticamente los pagos recibidos. |
| 📲 Segundo plano | Continúa trabajando con la pantalla apagada. |
| 👥 Gestión de personal | Permite administrar trabajadores y cajeros. |
| 🔎 Buscador | Encuentra operaciones fácilmente. |
| 🌙 Modo oscuro | Personaliza la apariencia de la aplicación. |
| 📱 Control de celulares | Administra los dispositivos conectados. |

---

## 💳 PLATAFORMAS DE PAGO

| Plataforma | Compatibilidad |
|:---:|:---|
| 💜 **Yape** | Lectura de notificaciones |
| 💙 **Plin** | Lectura de notificaciones |
| 🏦 **Bancos** | Aplicaciones compatibles |

*La detección depende de las notificaciones emitidas por cada aplicación y de los permisos concedidos en Android.*

---

## 👑 TIPOS DE CUENTA

### 🟡 CUENTA DEL DUEÑO

- 🏪 Vincular y administrar su tienda.
- 💰 Consultar todos los pagos recibidos.
- 👥 Registrar y eliminar trabajadores.
- 📲 Compartir accesos mediante WhatsApp.
- 📊 Consultar las operaciones del negocio.
- 🔐 Administrar su sesión.

### 🔵 CUENTA DEL TRABAJADOR / CAJERO

- 🔑 Acceder mediante código de tienda, DNI y PIN.
- 💰 Consultar los pagos recibidos.
- 🔎 Buscar operaciones.
- 📋 Filtrar por Yape, Plin y bancos.
- 👁️ Consultar movimientos en modo de solo lectura.

---

## 📱 INTERFAZ DE LA APLICACIÓN

| Icono | Pestaña | Funcionalidad |
|:---:|:---|:---|
| 🏠 | **Inicio** | Último pago, recaudación diaria, operaciones e historial. |
| 📲 | **Apps** | Selección de aplicaciones de pago. |
| 🏪 | **Tienda** | Vinculación del negocio, personal e información legal. |

---

## ☁️ TECNOLOGÍA Y SINCRONIZACIÓN

![Firebase](https://img.shields.io/badge/Firebase-FFCA28?style=flat-square&logo=firebase&logoColor=black)
![Firestore](https://img.shields.io/badge/Cloud_Firestore-FF6F00?style=flat-square&logo=firebase&logoColor=white)
![Android](https://img.shields.io/badge/Android-3DDC84?style=flat-square&logo=android&logoColor=white)

SolPerú utiliza **Firebase Firestore** para sincronizar los pagos validados.

**Estructura de almacenamiento:**

```text
negocios/
└── {id}/
    └── pagos/
        ├── Pago 1
        ├── Pago 2
        └── Pago 3
```

Los registros se reflejan en el monitor web para facilitar el seguimiento de los cobros.

---

## 📡 CONTROL DE CELULARES

Cada cuenta tiene un límite de dispositivos conectados.

| 👤 Tipo de cuenta | 📱 Celulares permitidos |
|:---|:---:|
| 👑 Dueño | 1 |
| 👑 Dueño – Plan Franquicia | 3 |
| 👨‍💼 Trabajador | 1 |

**Características del control:**

- Si se alcanza el límite, se cierra la sesión del dispositivo más antiguo.
- El dispositivo desplazado recibe un aviso de cierre de sesión.
- Al cerrar sesión, se libera el cupo.
- La aplicación y la web tienen límites independientes.
- Los servicios en segundo plano comprueban periódicamente los cupos.
- Los errores de conexión no provocan expulsiones.

---

## 🔐 RECUPERACIÓN DE ACCESO

**👑 Dueño:** puede solicitar el cambio de contraseña mediante WhatsApp.

**👨‍💼 Trabajador:** si olvida su PIN, el dueño debe eliminarlo y registrarlo nuevamente desde Personal / Cajeros.

### 📞 SOPORTE POR WHATSAPP

[![CONTACTAR SOPORTE](https://img.shields.io/badge/CONTACTAR_SOPORTE-WHATSAPP-25D366?style=for-the-badge&logo=whatsapp&logoColor=white)](https://wa.me/51900725974)

**Número:** 900 725 974

---

## 📥 ¿CÓMO INSTALAR SOL PERÚ?

1. Pulsa el botón verde **DESCARGAR SOL PERÚ**.
2. Espera a que se descargue el archivo APK.
3. Abre el archivo descargado.
4. Si Android lo solicita, habilita la instalación de aplicaciones desconocidas para tu navegador o administrador de archivos.
5. Confirma la instalación.
6. Abre SolPerú y concede los permisos de notificaciones necesarios.
7. Inicia sesión y configura tu tienda.

---

## 🛡️ PRIVACIDAD Y SEGURIDAD

SolPerú utiliza los permisos de notificaciones para identificar los pagos recibidos en las aplicaciones seleccionadas por el usuario.

Es necesario conceder los permisos correspondientes para el funcionamiento de la validación automática.

---

## 📋 INFORMACIÓN DEL PROYECTO

| Información | Detalle |
|:---|:---|
| ☀️ Aplicación | SolPerú |
| 📱 Plataforma | Android |
| 📦 Formato | APK |
| 🔢 Versión publicada | 1.2.1 |
| ☁️ Base de datos | Firebase Firestore |
| 🏢 Desarrollador | Grupo Salazar |
| 🇵🇪 País | Perú |
| 💬 Soporte | 900 725 974 |

---

## 🔗 ENLACES OFICIALES

- 📲 [Descargar SolPerú APK](https://github.com/aldosalazar2025-oss/SOL-PERU-APK/releases/download/1.2.1/app.sol.peru.apk)
- 📦 [Todas las versiones](https://github.com/aldosalazar2025-oss/SOL-PERU-APK/releases)
- 💻 [Repositorio oficial de GitHub](https://github.com/aldosalazar2025-oss/SOL-PERU-APK)
- 💬 [Soporte por WhatsApp](https://wa.me/51900725974)

---

# ☀️ SOL PERÚ

### 💛 MÁS CONTROL. MÁS CONFIANZA. MEJORES NEGOCIOS.

**Tecnología que impulsa tu negocio.**

Desarrollado con dedicación por:

# 🏢 GRUPO SALAZAR 🇵🇪

© Todos los derechos reservados.
