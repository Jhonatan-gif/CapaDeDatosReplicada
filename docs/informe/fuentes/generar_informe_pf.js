// Informe técnico · Tarea 7 · LogiAndes · genera Tipan_Jhonatan_Tarea7.docx
const fs = require("fs");
const path = require("path");
const {
  Document, Packer, Paragraph, TextRun, ImageRun, Table, TableRow, TableCell, Header,
  AlignmentType, WidthType, BorderStyle, ShadingType, PageNumber, TabStopType, PageBreak,
  LevelFormat, VerticalAlign,
} = require("docx");

const FUENTE = "Times New Roman";
const TAM = 23;            // 11.5 pt
const VINO = "7B2432";
const ANCHO = 9360;        // carta con márgenes de 1"
const REPO = "https://github.com/Jhonatan-gif/CapaDeDatosReplicada/tree/proyecto-final";
const TITULO = "Plataforma logística LogiAndes: resiliente, segura, escalable y observable";

// ---- texto con marcas: **negrita**, ~cursiva~, `código`
function runs(texto, base = {}) {
  const out = [];
  const re = /(\*\*[^*]+\*\*|~[^~]+~|`[^`]+`)/g;
  let i = 0, m;
  while ((m = re.exec(texto))) {
    if (m.index > i) out.push(new TextRun({ text: texto.slice(i, m.index), font: FUENTE, size: TAM, ...base }));
    const t = m[0];
    if (t.startsWith("**")) out.push(new TextRun({ text: t.slice(2, -2), bold: true, font: FUENTE, size: TAM, ...base }));
    else if (t.startsWith("~")) out.push(new TextRun({ text: t.slice(1, -1), italics: true, font: FUENTE, size: TAM, ...base }));
    else out.push(new TextRun({ text: t.slice(1, -1), font: "Consolas", size: TAM - 4, ...base }));
    i = m.index + t.length;
  }
  if (i < texto.length) out.push(new TextRun({ text: texto.slice(i), font: FUENTE, size: TAM, ...base }));
  return out;
}
const P = (t, o = {}) => new Paragraph({ children: runs(t, o.run), alignment: o.align ?? AlignmentType.JUSTIFIED,
  spacing: { after: o.after ?? 90, line: 264 }, indent: o.sangria === false ? undefined : { firstLine: o.firstLine ?? 360 },
  keepNext: o.keepNext, pageBreakBefore: o.salto });
const Pn = (t, o = {}) => P(t, { ...o, sangria: false });
const H1 = (t, o = {}) => new Paragraph({ children: [new TextRun({ text: t, bold: true, font: FUENTE, size: 25, color: VINO })],
  spacing: { before: 150, after: 80 }, keepNext: true, pageBreakBefore: o.salto });
const H2 = (t) => new Paragraph({ children: [new TextRun({ text: t, bold: true, italics: true, font: FUENTE, size: TAM })],
  spacing: { before: 90, after: 50 }, keepNext: true });
const viñeta = (t) => new Paragraph({ children: runs(t), numbering: { reference: "vinetas", level: 0 },
  alignment: AlignmentType.JUSTIFIED, spacing: { after: 40, line: 252 } });
const code = (lineas) => lineas.map((l, k) => new Paragraph({
  children: [new TextRun({ text: l || " ", font: "Consolas", size: 16 })],
  shading: { type: ShadingType.CLEAR, fill: "F4F1EC", color: "auto" },
  spacing: { after: k === lineas.length - 1 ? 100 : 0, line: 220 }, keepLines: true, keepNext: k < lineas.length - 1,
  indent: { left: 120, right: 120 } }));

let nFig = 0, nTab = 0;
function rotulo(tipo, n, titulo) {
  return [
    new Paragraph({ children: [new TextRun({ text: `${tipo} ${n}`, bold: true, font: FUENTE, size: TAM })], spacing: { before: 80, after: 0 }, keepNext: true }),
    new Paragraph({ children: [new TextRun({ text: titulo, italics: true, font: FUENTE, size: TAM })], spacing: { after: 60 }, keepNext: true }),
  ];
}
const nota = (t) => new Paragraph({ children: [new TextRun({ text: "Nota. ", italics: true, font: FUENTE, size: 19 }), ...runs(t, { size: 19 })],
  spacing: { after: 120, line: 240 }, alignment: AlignmentType.JUSTIFIED });

function figura(archivo, titulo, notaTxt, anchoPx = 620) {
  nFig++;
  const img = fs.readFileSync(archivo);
  const w = img.readUInt32BE(16), h = img.readUInt32BE(20);
  return [...rotulo("Figura", nFig, titulo),
    new Paragraph({ children: [new ImageRun({ type: "png", data: img, transformation: { width: anchoPx, height: Math.round(anchoPx * h / w) },
      altText: { title: titulo, description: titulo, name: path.basename(archivo) } })], alignment: AlignmentType.CENTER, keepNext: true }),
    nota(notaTxt)];
}

const borde = { style: BorderStyle.SINGLE, size: 4, color: "999999" };
const sinBorde = { style: BorderStyle.NONE, size: 0, color: "FFFFFF" };
function tabla(titulo, cab, filas, anchos, notaTxt, o = {}) {
  nTab++;
  const total = anchos.reduce((a, b) => a + b, 0);
  const t = TAM - (o.reducir ?? 4);
  const celda = (txt, i, esCab, k) => new TableCell({
    width: { size: anchos[i], type: WidthType.DXA }, verticalAlign: VerticalAlign.CENTER,
    margins: { top: 30, bottom: 30, left: 70, right: 70 },
    borders: { top: esCab ? borde : sinBorde, bottom: esCab || k === filas.length - 1 ? borde : { style: BorderStyle.SINGLE, size: 2, color: "DDDDDD" }, left: sinBorde, right: sinBorde },
    shading: esCab ? { type: ShadingType.CLEAR, fill: "EFE7E2", color: "auto" } : undefined,
    children: [new Paragraph({ children: esCab ? [new TextRun({ text: txt, bold: true, font: FUENTE, size: t })] : runs(String(txt), { size: t }),
      spacing: { after: 0, line: 228 }, alignment: AlignmentType.LEFT })],
  });
  const tab = new Table({ width: { size: total, type: WidthType.DXA }, columnWidths: anchos,
    rows: [new TableRow({ tableHeader: true, cantSplit: true, children: cab.map((c, i) => celda(c, i, true)) }),
      ...filas.map((f, k) => new TableRow({ cantSplit: true, children: f.map((c, i) => celda(c, i, false, k)) }))] });
  return [...rotulo("Tabla", nTab, titulo), tab, notaTxt ? nota(notaTxt) : new Paragraph({ spacing: { after: 100 }, children: [] })];
}
const X = JSON.parse(fs.readFileSync(path.join(__dirname, "resultados.json"), "utf8"));
const PARES = fs.existsSync(path.join(__dirname, "pares.json")) ? JSON.parse(fs.readFileSync(path.join(__dirname, "pares.json"), "utf8")) : null;
const RAIZ = "C:/Users/JT-DEV/Documents/Proyectos/DIPLOMADO/logiandes/";
const F = (n) => RAIZ + n;
const cen = (t, o = {}) => new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: o.after ?? 200 },
  children: [new TextRun({ text: t, font: FUENTE, size: o.size ?? TAM, bold: o.bold, italics: o.italics, color: o.color })] });
const portada = [
  new Paragraph({ spacing: { before: 2000 }, children: [] }),
  cen("Plataforma logística LogiAndes", { size: 36, bold: true, after: 60 }),
  cen("resiliente, segura, escalable y observable", { size: 30, bold: true, after: 300 }),
  cen("Proyecto Final · integra los Entregables 1 a 7 · RDA1, RDA2 y RDA3", { size: 25, after: 1100 }),
  cen("Jhonatan Tipan", { size: 25, bold: true, after: 300 }),
  cen("Universidad de las Américas, UDLA Posgrados"),
  cen("Diplomado en Infraestructura y Arquitectura Cloud", { after: 400 }),
  new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 200 }, children: [
    new TextRun({ text: "Repositorio (etiqueta proyecto-final): ", font: FUENTE, size: TAM }),
    new TextRun({ text: REPO, font: FUENTE, size: TAM, color: "1A5FA8", underline: {} })] }),
  cen("Video de demostración (≤ 10 min): enlace entregado en el aula virtual", { italics: true, after: 400 }),
  cen("28 de diciembre de 2026"),
];
const cuerpo = [
  H1("1. Propósito e integración de los entregables", { salto: true }),
  P("Este documento integra los siete entregables de LogiAndes en **un único repositorio reproducible** y demuestra con evidencia empírica que la plataforma cumple los tres resultados de aprendizaje: alta disponibilidad y tolerancia a fallos (RDA1), integración y rendimiento de la capa de datos (RDA2) y escalabilidad ajustada a la demanda (RDA3). No se añadieron funcionalidades: se consolidaron las piezas, se cerraron riesgos de la revisión inicial y se ejecutaron experimentos de falla y de carga con el tablero operativo como fuente de evidencia. Cuando un objetivo no se cumplió se indica la causa y la mejora propuesta."),
  ...tabla("Entregables integrados en el repositorio",
    ["Entregable", "Contenido", "Carpeta"],
    [["E1 Arquitectura", "Características priorizadas, SLO, C4, ADR 0001–0003, revisión Well-Architected", "`docs/`"],
     ["E2 Infraestructura como código", "OpenTofu: red, cómputo, balanceador, cloud-init endurecido", "`infra/`"],
     ["E3 Capa de datos", "PostgreSQL 3 nodos con Patroni, etcd, HAProxy, pgBackRest; ADR 0004", "`data/`"],
     ["E4 Almacenamiento", "MinIO 4 nodos EC:2, KES + Vault, SSE-KMS, rotación; ADR 0005", "`storage/`"],
     ["E5 Eventos y SAGA", "RabbitMQ 3 nodos con colas de quórum, outbox, consumidores idempotentes; ADR 0006", "`messaging/`, `services/`"],
     ["E6 Borde y Zero Trust", "Nginx + ModSecurity CRS, Keycloak OIDC, Istio mTLS STRICT; ADR 0007", "`k8s/`"],
     ["E7 Escalado", "HPA con métrica personalizada, KEDA con escalado a cero; ADR 0008", "`scaling/`, `load/`"],
     ["Proyecto Final", "Makefile, tablero y alertas SLO, experimentos de caos, prueba de humo", "`Makefile`, `observability/`, `chaos/`"]],
    [2300, 5000, 2060], "Elaboración propia.", { reducir: 2 }),

  H1("2. Componente 1 · Arquitectura final"),
  P("La arquitectura mantiene el estilo de **microservicios orientados a eventos** (ADR-0001) con la SAGA orquestada para el flujo de pedido (ADR-0006). La Figura 1 es el diagrama C4 de despliegue: muestra en qué red y nodo corre cada contenedor. En el laboratorio todo corre en un equipo (Docker + kind con un nodo); en producción, según la enmienda T6 del ADR-0003, Kubernetes corre como k3s sobre las VM de la Tarea 2 en dos zonas, con un NLB delante del borde. Los diagramas C4 de contexto y de contenedores de la Tarea 1 están en `docs/diagramas/` y se reproducen en el Anexo A."),
  ...figura(F("docs/informe/figuras/pf-c4-despliegue.png"), "C4 de despliegue: nodos, redes y contenedores de LogiAndes",
    "Generado con docs/informe/fuentes/diagramas_pf.py. Elaboración propia.", 610),
  ...tabla("Índice de ADR (estado actualizado)",
    ["ADR", "Decisión", "Estado"],
    [["0001", "Estilo arquitectónico: microservicios orientados a eventos", "Aceptado"],
     ["0002", "Estrategia de recuperación: conmutación automática ≤ 60 s, RPO ≤ 1 min, respaldo fuera del sitio", "Aceptado · verificado (T3, PF)"],
     ["0003 (+ enmiendas T4 y T6)", "Modelo de despliegue: nube con VM IaC; Kubernetes k3s sobre las VM en producción", "Aceptado · enmendado"],
     ["0003b", "Infraestructura base con OpenTofu (Tarea 2)", "Aceptado"],
     ["0004", "Replicación síncrona por quórum (ANY 1) para no perder pedidos confirmados", "Aceptado · verificado (PF: RPO 0)"],
     ["0005 / 0005b", "Residencia de datos (mixta) y plataforma de objetos MinIO + KES + Vault", "Aceptado"],
     ["0006", "Coordinación de la SAGA: orquestación (Parallel Saga, Ford et al.)", "Aceptado"],
     ["0007 / 0007b / 0007c", "Malla Istio; JWT validado en el sidecar; CRS PL1 en bloqueo", "Aceptado"],
     ["0008", "Estrategia de escalado: HPA (CPU + sol/s) y KEDA por cola con escalado a cero", "Aceptado · SLO bajo saturación no concluyente"]],
    [2000, 5560, 1800], "Archivos en docs/adr/. Elaboración propia.", { reducir: 2 }),
  H2("Revisión Well-Architected final"),
  P("La Tabla 3 compara los riesgos altos (HRI) y medios (MRI) de la revisión inicial con su estado actual. De los 19 riesgos, **14 quedan mitigados** (4 de ellos de forma parcial), 3 aceptados con justificación y 2 pendientes; ninguno de los pendientes es de seguridad de datos."),
  ...tabla("Matriz de riesgos: revisión inicial frente a estado final",
    ["ID", "Riesgo inicial (nivel)", "Estado final", "Evidencia o justificación"],
    [["R-01", "BD sin réplica, SPOF (Alto)", "**Mitigado**", "Patroni 3 nodos síncrono; E2: conmutación en " + X.e2_rto_s + " s, RPO 0"],
     ["R-02", "Caché de un nodo (Alto)", "Aceptado", "La caché no se implementó: las lecturas van a réplicas vía HAProxy ro"],
     ["R-03", "Broker MQTT único (Alto)", "Pendiente", "Fuera del alcance de los entregables; el rastreo por HTTPS cubre el flujo"],
     ["R-04", "Conmutación y restauración no probadas (Alto)", "**Mitigado**", "T3 (4 escenarios + PITR), T4 (restauración desde MinIO), PF E2"],
     ["R-05", "Un solo NAT (Medio)", "**Mitigado** (diseño)", "infra/ elimina el NAT: subredes privadas sin salida general y endpoints de VPC (T2)"],
     ["R-06", "Terceros sin cortocircuito (Medio)", "**Mitigado** (parcial)", "Reintentos 5 s/30 s/2 min, DLQ, delivery-limit (T5); sin circuit breaker"],
     ["R-07", "DR regional sin IaC ni runbook (Alto)", "**Mitigado** (parcial)", "`make up` reproducible y runbooks; falta medir el tiempo desde cero y el simulacro regional"],
     ["R-08", "Datos personales sin clasificación (Alto)", "**Mitigado**", "Inventario y residencia (ADR-0005), SSE-KMS por dominio"],
     ["R-09", "Secretos sin gestor (Alto)", "**Mitigado** (parcial)", "Vault + KES y Secrets desde archivos fuera de Git; falta llevar la clave de cifrado de pgBackRest a Vault"],
     ["R-10", "API sin WAF ni límite (Medio)", "**Mitigado**", "CRS PL1 en bloqueo, 20 r/s por IP (T6: 23/23 pruebas)"],
     ["R-11", "SSH con llaves (Medio)", "**Mitigado**", "Bastión y endurecimiento SSH en cloud-init (T2)"],
     ["R-12", "Sin detección de amenazas (Medio)", "Aceptado", "Registros del WAF e Istio; sin SIEM por alcance del laboratorio"],
     ["R-13", "Pico 3× y p95 no validados (Medio)", "**Mitigado** (con hallazgo)", "T7: p95 < 400 ms hasta ~22 sol/s; por encima, límite del nodo"],
     ["R-14", "Histórico GPS sin particionar (Medio)", "Pendiente", "Sin datos GPS reales en el laboratorio"],
     ["R-15", "Sin etiquetas ni presupuestos (Medio)", "**Mitigado**", "Etiquetas en infra/; análisis FinOps (sección 7)"],
     ["R-16", "Cómputo sin dimensionar (Medio)", "**Mitigado**", "Requests por p95 medido; escalado a cero; recomendaciones FinOps"],
     ["R-17", "SLI sin instrumentar ni alertas de consumo (Alto)", "**Mitigado**", "Tablero como código y alertas por tasa de consumo (sección 4)"],
     ["R-18", "Despliegues manuales (Medio)", "Aceptado", "Makefile reproducible; CI/CD con GitOps queda como siguiente paso"],
     ["R-19", "Sin runbooks (Medio)", "**Mitigado**", "docs/runbooks/: claves, DLQ, borde y malla, SLO"]],
    [700, 2900, 1700, 4060], "Riesgos nuevos de las tareas (R-20 a R-40, PERF-5 a PERF-7) en docs/resultados-tarea*.md. Elaboración propia.", { reducir: 4 }),

  H1("3. Componente 2 · Despliegue reproducible"),
  P("El `Makefile` de la raíz levanta la solución en orden de dependencias: `make up` ejecuta `secretos` (genera secretos y certificados locales, fuera de Git), `datos` (T3), `almacenamiento` (T4, con desellado de Vault), `mensajeria` (T5), `k8s` (T6: kind, Istio, Keycloak, borde y servicios), `escalado` (T7) y `observabilidad` (PF). `make test` ejecuta la prueba de humo extremo a extremo, `make chaos` los experimentos, `make load` la rampa de k6 y `make down` destruye el laboratorio. La infraestructura en la nube de la Tarea 2 se opera con `make infra-plan / infra-apply / infra-destroy` (OpenTofu)."),
  P("**Tiempo de despliegue desde cero.** " + X.tiempo_up_texto + " Este tiempo forma parte del RTO ante la pérdida total del sitio (ADR-0002): con el objetivo de restauración de ≤ 4 h, el despliegue más la restauración PITR (12,7 s para 2 M filas en la T3) dejan margen amplio; el factor dominante en un sitio real sería la reposición de la infraestructura en otra región."),
  P("**Ningún secreto está en el repositorio.** Los secretos viven en `*/.secretos/` y los certificados en `*/tls/generados/`, excluidos por `.gitignore`; antes de cada etiqueta se escanearon los archivos versionados (JWT, claves privadas, contraseñas) y se incluye `.gitleaks.toml` para `make secretos-escanear`."),

  H1("4. Componente 3 · Observabilidad"),
  P("El tablero **LogiAndes · Operación** está versionado en `observability/tablero-operativo.json` y complementa el de escalado de la T7 (`scaling/dashboards/`). Incluye: SLI de disponibilidad del SLO-1 (respuestas no-5xx y < 400 ms), presupuesto de error restante, p95 y tasa de error de la API de pedidos, tasa de consumo del presupuesto en 5 min, 1 h y 6 h, colas de negocio y DLQ, réplicas por servicio y respuestas 401/403/429 vistas en el borde."),
  ...tabla("Alertas por tasa de consumo del presupuesto (SLO-1 = 99,9 %, presupuesto 0,1 %)",
    ["Alerta", "Condición (ventana larga y corta)", "Presupuesto consumido", "Severidad"],
    [["PresupuestoErrorConsumoRapido", "tasa > 14,4× en 1 h **y** en 5 min", "2 % en 1 h", "Página"],
     ["PresupuestoErrorConsumoMedio", "tasa > 6× en 6 h **y** en 30 min", "5 % en 6 h", "Página"],
     ["PresupuestoErrorConsumoLento", "tasa > 1× en 3 d **y** en 6 h", "10 % en 3 d", "Ticket"],
     ["MensajesEnDLQ", "mensajes en cualquier DLQ durante 1 min", "—", "Ticket"]],
    [2800, 3000, 1900, 1660], "Reglas en observability/reglas-slo.yaml; runbook en docs/runbooks/slo-api-pedidos.md. Elaboración propia.", { reducir: 2 }),
  P("**Pendiente reconocido: registros en Loki con `trace_id` y trazas distribuidas.** No se desplegaron: el nodo del laboratorio ya se satura a ~22 sol/s (T7) y Loki + Tempo + el colector agregan ~1,5 GiB de memoria que el equipo no tiene. Hoy la correlación se hace con el `x-request-id` que el borde y Envoy propagan y con el `pedido_id`/`message_id` presentes en cada registro y mensaje. El plan es OpenTelemetry Collector con propagación `traceparent` en las cabeceras AMQP, Loki para los registros y Tempo para las trazas. Tampoco hay contadores nativos de los 403 del WAF (Nginx no los exporta): el tablero muestra los códigos que ve el sidecar del borde y el detalle está en el registro de ModSecurity; la mejora es `nginx-prometheus-exporter`."),

  H1("5. Componente 4 · Resiliencia (RDA1)"),
  P("Los experimentos se ejecutaron con `make chaos` (`chaos/experimentos.sh`) bajo una carga moderada constante de **10 pedidos/s durante 13 min** a través del borde, con JWT, mTLS y WAF activos. Cada respuesta 201 registra el `pedido_id` confirmado al cliente para compararlo con la base de datos (método de la Tarea 3). Las hipótesis y los criterios de éxito se fijaron antes de ejecutar."),
  ...tabla("Experimentos de resiliencia: hipótesis, objetivo y resultado medido",
    ["Experimento", "Hipótesis y criterio de éxito", "Resultado medido", "¿Cumple?"],
    [["E1 Pérdida de capacidad de aplicación (mitad de los Pods de pedidos y uno del orquestador eliminados a la fuerza)", "El servicio sigue respondiendo; errores dentro del presupuesto; las réplicas se reponen", X.e1, X.e1_ok],
     ["E2 Caída del primario de PostgreSQL (SIGKILL al contenedor líder)", "Conmutación ≤ 60 s (ADR-0002), RPO = 0 escrituras confirmadas perdidas, sin split-brain", X.e2, X.e2_ok],
     ["E3 Caída de un consumidor (facturación en 0 réplicas durante 90 s)", "Sin pérdida de mensajes; la cola crece y se vacía al recuperar; facturas = pedidos confirmados", X.e3, X.e3_ok]],
    [2500, 2700, 3200, 960], "Línea de tiempo y evidencias en chaos/resultados/ y load/resultados/caos-*. Elaboración propia.", { reducir: 4 }),
  ...tabla("Comparación con los objetivos de la Tarea 1",
    ["Objetivo", "Valor objetivo", "Medido", "Fuente"],
    [["RTO conmutación de la BD", "≤ 60 s (ADR-0002); ≤ 15 min por AZ", X.e2_rto_s + " s", "PF E2 · T3: 25,8–31,0 s"],
     ["RPO caída del primario", "≤ 1 min y «no perder pedidos confirmados»", X.e2_rpo, "PF E2 · T3 (síncrono): 0"],
     ["RTO restauración desde respaldo", "≤ 4 h", "10,7 s hasta la promoción (100 000 filas)", "T4: restauración desde repo2 en MinIO"],
     ["RPO restauración", "≤ 15 min", "WAL archivado cada ≤ 60 s", "T3, T4"],
     ["Pérdida de mensajes", "0", X.e3_perdidas, "PF E3 · T5: 0 en 45 000 pedidos"],
     ["Disponibilidad durante la falla", "SLO-1 99,9 % (mensual)", X.disponibilidad, "k6 de la corrida de caos"]],
    [2500, 2700, 2300, 1860], "Elaboración propia.", { reducir: 3 }),
  P(X.analisis_caos),
  P("**Desviación reconocida (E1).** El enunciado pide apagar o drenar un nodo de aplicación. El laboratorio tiene **un solo nodo de Kubernetes** (es también el plano de control), así que drenarlo detiene toda la plataforma. Se reprodujo el efecto que tendría la caída de un nodo con 2 de 4 réplicas: la pérdida abrupta de la mitad de la capacidad de pedidos. En producción (k3s en 3 VM, ADR-0003) el experimento correcto es `kubectl drain` con `PodDisruptionBudget` y `topologySpreadConstraints` por zona; queda como prueba pendiente del primer despliegue en la nube. **Controles Zero Trust activos durante todos los experimentos:** mTLS STRICT, autorización por identidad, JWT validado en el sidecar y CRS en bloqueo (verificados en la T6, 23/23 pruebas)."),

  H1("6. Componente 5 · Integración y rendimiento de datos (RDA2)"),
  P("**Flujo extremo a extremo.** `make test` (`chaos/prueba-humo.sh`) obtiene un token OIDC de Keycloak, crea un pedido a través del borde (WAF + JWT + mTLS), espera a que la SAGA lo lleve a CONFIRMADO (orquestador → rastreo asigna vehículo → facturación emite → notificaciones envía, todo por RabbitMQ) y consulta la factura por la API. Luego verifica en PostgreSQL la SAGA, la factura, la notificación y los seguimientos del mismo `pedido_id`. " + X.humo),
  P("**Trazabilidad del flujo.** Como no hay trazas distribuidas (sección 4), la evidencia de la propagación de contexto por RabbitMQ es el `pedido_id` y el `message_id` que cada evento lleva desde el outbox hasta cada consumidor, y la tabla `orquestador.saga_transiciones`, que registra cada paso con su hora. Es una correlación por identificador, no una traza con tiempos por tramo: es la principal brecha del RDA2 y su corrección (OpenTelemetry con `traceparent` en AMQP) se detalla en la sección 9. El flujo del portal con PKCE se verificó en la T6 con los usuarios del realm; la prueba de humo usa credenciales de cliente para poder automatizarse."),
  P("**Respaldo verificado.** En la T4 pgBackRest se reconfiguró con un segundo repositorio (`repo2`) en el bucket `pg-backups` de MinIO (4 nodos, EC:2, SSE-KMS con `clave-respaldos`). `pgbackrest verify` validó **1 280/1 280 archivos y 6/6 segmentos WAL**, y la restauración de prueba en una red aislada llegó a la promoción en **10,7 s** con 100 000 filas y md5 idéntico al origen. El cifrado del repositorio de pgBackRest (AES-256-CBC con clave propia) y el SSE-KMS de MinIO son dos capas independientes: la primera protege frente a quien acceda al bucket y la segunda frente a quien acceda a los discos."),
  P("**Latencia de la capa de datos.** Durante la carga de los experimentos se midieron las consultas principales del flujo (pedido + SAGA por clave primaria, seguimientos y factura por `pedido_id`) sobre el primario: " + X.latencia + " El presupuesto de latencia del SLO-1 es 400 ms extremo a extremo; asignando 100 ms a la capa de datos, el p95 queda **dentro del presupuesto**. `pg_stat_statements` no estaba habilitado (requiere reinicio con `shared_preload_libraries`); se propone activarlo en la siguiente ventana de mantenimiento."),

  H1("7. Componente 6 · Escalabilidad y costo (RDA3)"),
  P("La Tarea 7 demostró el escalado de **salida y de entrada** de la API y de los consumidores con tres perfiles de k6 (Figura 2): el HPA de pedidos pasó de 2 a 5 réplicas en la rampa y regresó a 2 tras la ventana de 300 s; KEDA activó facturación y notificaciones desde 0 en 10–20 s y las devolvió a 0 tras el `cooldownPeriod`. La relación entre carga, réplicas, p95 y errores está en el tablero de escalado. El hallazgo principal fue el **límite de un solo nodo**: desde ~22 sol/s del flujo completo la CPU del nodo pasa del 92 % y más réplicas no bajan la latencia (p95 de ~10 s en la rampa, 8,8 % de errores). Hasta ese punto, el p95 se mantuvo en 71 ms con 0 errores."),
  ...figura(F("docs/informe/figuras/t7-rampa.png"), "Rampa de la Tarea 7: carga, réplicas, p95, errores y colas", "Muestras cada 10 s. Elaboración propia.", 560),
  P("**Análisis de costo por capacidad.** Se estimó el costo de la arquitectura de producción (ADR-0003: k3s sobre VM, BD, broker y almacenamiento en VM propias) con precios **de referencia de instancias bajo demanda** de un proveedor de nube (2 vCPU/8 GB ≈ 0,096 USD/h; 4 vCPU/16 GB ≈ 0,192 USD/h; 2 vCPU/4 GB ≈ 0,042 USD/h; balanceador ≈ 0,023 USD/h). Son estimaciones para comparar escenarios, sin almacenamiento en bloque ni transferencia, y deben confirmarse con la calculadora del proveedor y la región elegida en el ADR-0005. La capacidad por escenario se dimensiona con lo medido en la T7: ~22 pedidos/s por cada 8 vCPU de la pila completa."),
  ...tabla("Costo por capacidad (Tabla 2 del enunciado)",
    ["Escenario", "Nodos / réplicas", "Costo por hora (USD)", "Pedidos por hora", "Costo por 1 000 pedidos (USD)"],
    [["Capacidad mínima (noche, 3 pedidos/s)", "k3s 3 × 2 vCPU; BD 3 × 2 vCPU; RabbitMQ 3 y MinIO 4 × 2 vCPU/4 GB; Vault/KES; LB · pedidos 2, consumidores 0–1", "0,91", "10 800", "**0,084**"],
     ["Carga media (15 pedidos/s)", "Igual que la mínima · pedidos 2–3, consumidores 1–2", "0,91", "54 000", "**0,017**"],
     ["Pico de temporada alta (3× = 45 pedidos/s)", "k3s 3 × 4 vCPU; BD 3 × 4 vCPU; resto igual · pedidos 5, consumidores 3–4", "1,49", "162 000", "**0,009**"]],
    [2300, 3500, 1200, 1100, 1260], "Mínima: 0,288 (k3s) + 0,288 (BD) + 0,125 (RabbitMQ) + 0,168 (MinIO) + 0,021 (Vault/KES) + 0,023 (LB) ≈ 0,91 USD/h. Pico: k3s y BD a 4 vCPU (+0,576) ≈ 1,49 USD/h. Elaboración propia.", { reducir: 3 }),
  P("El costo por pedido baja con la carga porque la base (BD, broker, almacenamiento) es fija: **de noche se paga 9 veces más por pedido que en el pico**. Recomendaciones: (1) **compromisos de 1 año para la base fija** (BD, broker, almacenamiento: ~0,6 USD/h que no varían) — los descuentos típicos de 30–40 % se aplican justo a la parte que no escala; (2) **mantener el escalado a cero** de facturación y notificaciones y extenderlo a entornos no productivos, que además deben **apagarse fuera de horario** (12 h/día ⇒ −50 % de su costo); (3) **dimensionar correctamente los sidecars** (en la T7 consumían ≈ 40 % de la CPU de la aplicación; `concurrency: 2` ya redujo hilos) y evaluar Istio ambient, sin sidecar; (4) **PgBouncer** para que más réplicas no exijan una BD más grande (`max_connections = 100` fue el límite en la T7); (5) Cluster Autoscaler para pagar los nodos de 4 vCPU solo durante el pico."),

  H1("8. Retroalimentación entre pares (Sesión 12)"),
  ...(PARES ? [P(PARES.intro), ...tabla("Retroalimentación recibida e incorporación", ["Comentario recibido", "Respuesta y cambio realizado", "Dónde"], PARES.filas, [3300, 4300, 1760], "Elaboración propia.", { reducir: 2 })]
    : [P("**[COMPLETAR ANTES DE EXPORTAR: comentarios recibidos en la Sesión 12 y cómo se incorporaron.]**")]),

  H1("9. Riesgos residuales, lecciones aprendidas y conclusiones"),
  viñeta("**Un solo nodo en el laboratorio.** Limita la capacidad (~22 sol/s) y obliga a aproximar el experimento de caída de nodo. Mitigación: k3s en 3 VM con PodDisruptionBudget, reparto por zona y Cluster Autoscaler."),
  viñeta("**Sin trazas distribuidas ni Loki.** La correlación es por identificadores. Mitigación: OpenTelemetry Collector, `traceparent` en AMQP, Loki y Tempo."),
  viñeta("**Plano de control compartido con la carga** (la T7 lo vio perder el liderazgo). Mitigación: nodos de control dedicados."),
  viñeta("**Experimentos pendientes en la nube:** drenado de nodo real, simulacro de DR regional y partición de red con circuit breaker."),
  P("**Lecciones.** (1) «Funciona en el caso feliz» no es «funciona»: casi todos los hallazgos valiosos (exclusiones del WAF que no cargaban, sonda de disponibilidad que sacaba Pods en el pico, oscilación de KEDA, política de MinIO que rompía el respaldo) aparecieron solo al probar con fallas y carga. (2) El RTO de la base lo domina la detección (`ttl` de Patroni), no la promoción. (3) Escalar en un nodo saturado no añade capacidad: la elasticidad necesita capacidad real debajo. (4) La replicación síncrona por quórum es la que cumple «no perder pedidos confirmados»."),
  P("**Conclusión.** LogiAndes queda integrada en un repositorio reproducible con `make up`, protegida por un borde con WAF, identidad OIDC y una malla Zero Trust, con datos replicados sin pérdida de escrituras confirmadas, respaldos cifrados y verificados, mensajería sin pérdidas ni duplicados y escalado automático por métricas y eventos. Los objetivos de RTO y RPO de la Tarea 1 se cumplieron con margen. Las brechas —trazas distribuidas, capacidad de un solo nodo y experimentos que exigen varios nodos— se reconocen con su causa y su plan."),
];
const anexos = [
  H1("Anexo A. Diagramas C4 de contexto y contenedores (Tarea 1)", { salto: true }),
  ...figura(F("docs/diagramas/c4-contexto.png"), "C4 de contexto", "Fuente: docs/diagramas/workspace.dsl. Elaboración propia.", 560),
  ...figura(F("docs/diagramas/c4-contenedores.png"), "C4 de contenedores", "Fuente: docs/diagramas/workspace.dsl. Elaboración propia.", 560),
  H1("Anexo B. Línea de tiempo de los experimentos"),
  ...code(X.linea),
  H1("Anexo C. Reproducción"),
  ...code(["make up          # despliegue completo desde cero (secretos locales fuera de Git)",
    "make test        # pedido extremo a extremo",
    "make chaos       # E1, E2, E3 bajo carga moderada",
    "make load        # rampa k6: escalado de salida y entrada",
    "make down        # destrucción del laboratorio"]),
];
const encabezado = new Header({ children: [new Paragraph({ tabStops: [{ type: TabStopType.RIGHT, position: ANCHO }],
  children: [new TextRun({ text: "LogiAndes · Proyecto Final", font: FUENTE, size: 18, italics: true, color: "555555" }),
    new TextRun({ children: ["\t", PageNumber.CURRENT], font: FUENTE, size: 20 })] })] });
const encabezadoPortada = new Header({ children: [new Paragraph({ alignment: AlignmentType.RIGHT, children: [new TextRun({ children: [PageNumber.CURRENT], font: FUENTE, size: 20 })] })] });
const borde4 = { style: BorderStyle.SINGLE, size: 12, color: VINO, space: 24 };
const doc = new Document({ creator: "Jhonatan Tipan", title: TITULO, description: "Proyecto Final LogiAndes",
  styles: { default: { document: { run: { font: FUENTE, size: TAM } } } },
  numbering: { config: [{ reference: "vinetas", levels: [{ level: 0, format: LevelFormat.BULLET, text: "•", alignment: AlignmentType.LEFT, style: { paragraph: { indent: { left: 540, hanging: 270 } } } }] }] },
  sections: [{ properties: { page: { size: { width: 12240, height: 15840 }, margin: { top: 1440, right: 1440, bottom: 1300, left: 1440, header: 600 },
    borders: { pageBorderTop: borde4, pageBorderBottom: borde4, pageBorderLeft: borde4, pageBorderRight: borde4 } }, titlePage: true },
    headers: { default: encabezado, first: encabezadoPortada }, children: [...portada, ...cuerpo, ...anexos] }] });
Packer.toBuffer(doc).then((b) => { fs.writeFileSync(path.join(__dirname, "Tipan_Jhonatan_ProyectoFinal.docx"), b); console.log("docx listo"); });
