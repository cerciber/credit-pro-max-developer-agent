## Estructura del Sistema

Tecnologías: **Next.js fullstack + TypeScript**.

Jerarquía base del flujo: **App Shell (host) -> Microfrontends de flujo -> Endpoints internos (App Router) -> Service -> Repository -> Core (mock/mulesoft)**.

### 1) Flujo funcional de crédito digital

El caso de uso se modela como un flujo secuencial:

- `Login`
- `Personalizar oferta`
- `Cuentas` (`/account`)
- `Beneficiarios` (`/beneficiary`)
- `Legalización` (`/legalization`, incluye OTC)
- `Finalización` (`/finalize`)

### 2) Repositorios/microfrontends del workspace

- `credit-pro-max-app-shell/` - Host/orquestador del flujo.
- `credit-pro-max-offer/` - Vista de personalización de oferta.
- `credit-pro-max-account/` - Vista de cuentas y forma de desembolso.
- `credit-pro-max-beneficiary/` - Vista de registro de beneficiarios.
- `credit-pro-max-legalization/` - Vista de legalización, OTC y cierre.
- `credit-pro-max-base/` - Base común de configuración/estructura.
- `bcs-loans-core-mock/` - Mock del core bancario para contratos API.
- `developer-agent/` - Automatización y prompts operativos.

### 3) Arquitectura por microfrontend (Next.js)

Estructura esperada por cada MS:

- `app/(public)/...` - vistas públicas (ej. login).
- `app/(private)/...` - vistas privadas del flujo.
- `app/api/` o `app/<endpoint>/route.ts` - endpoints internos.
- `app/components/` - componentes UI compartidos.
- `app/config/` - rutas y estáticos del cliente.
- `app/lib/` - helpers de cliente.
- `src/modules/<dominio>/schemas` - contratos de entrada/salida.
- `src/modules/<dominio>/services` - casos de uso de negocio.
- `src/modules/<dominio>/repository` - integración externa (core/mulesoft).
- `src/config/app-handler` - validación, auth y manejo de errores.

### 4) Patrón obligatorio de backend interno

Para endpoints de negocio, seguir este patrón:

1. `route.ts` valida input/output con `AppHandler`.
2. `service` orquesta el caso de uso.
3. `repository` ejecuta llamadas externas (`mulesoftApi` / core).

No poner lógica de integración directa al core dentro de `route.ts`.

### 5) Integración con core

- Core mock principal: `bcs-loans-core-mock/`.
- Ejemplos usados en legalización:
  - `POST /api/securityManagement/V1/validateOTC`
  - `POST /loans-management/v1/customer`
- Se consume desde `repository`, respetando contratos y headers requeridos.