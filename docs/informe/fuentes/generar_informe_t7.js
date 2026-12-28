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
const REPO = "https://github.com/Jhonatan-gif/CapaDeDatosReplicada/tree/entregable-7";
const TITULO = "Escalado automático basado en métricas y eventos en LogiAndes";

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
// ======================================================================= PORTADA
const cen = (t, o = {}) => new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: o.after ?? 200 },
  children: [new TextRun({ text: t, font: FUENTE, size: o.size ?? TAM, bold: o.bold, italics: o.italics, color: o.color })] });
const portada = [
  new Paragraph({ spacing: { before: 2400 }, children: [] }),
  cen("Escalado automático basado en métricas y eventos", { size: 34, bold: true, after: 60 }),
  cen("en LogiAndes", { size: 34, bold: true, after: 300 }),
  cen("Informe técnico · Tarea 7 (Entregable 7) · RDA3", { size: 25, after: 1300 }),
  cen("Jhonatan Tipan", { size: 25, bold: true, after: 300 }),
  cen("Universidad de las Américas, UDLA Posgrados"),
  cen("Diplomado en Infraestructura y Arquitectura Cloud"),
  cen("Proyecto integrador LogiAndes", { after: 400 }),
  new Paragraph({ alignment: AlignmentType.CENTER, spacing: { after: 400 }, children: [
    new TextRun({ text: "Repositorio (etiqueta entregable-7): ", font: FUENTE, size: TAM }),
    new TextRun({ text: REPO, font: FUENTE, size: TAM, color: "1A5FA8", underline: {} })] }),
  cen("28 de diciembre de 2026"),
];
const FIG = "C:/Users/JT-DEV/Documents/Proyectos/DIPLOMADO/logiandes/docs/informe/figuras/";
const F = (n) => FIG + n;
// ======================================================================= CUERPO
const cuerpo = [
  H1("1. Alcance y arquitectura del escalado", { salto: true }),
  P("Este entregable añade escalado automático a los servicios de la Tarea 6, que corren en **kind 1.37 (un nodo de 8 núcleos y 8,7 GiB)** dentro de la malla Istio con mTLS estricto y detrás del borde Nginx + ModSecurity. Se instalaron con Helm y versiones fijadas **metrics-server 3.14**, **Prometheus 31.3** (scrape cada 10 s), **Prometheus Adapter 5.5**, **Grafana 10.5** y **KEDA 2.21**; responden las tres APIs de métricas (`metrics.k8s.io`, `custom.metrics.k8s.io`, `external.metrics.k8s.io`) y `kubectl top pods` devuelve datos. El repositorio añade `scaling/` (valores de Helm, HPA, ScaledObjects, reglas del adaptador, tablero de Grafana y evidencias) y `load/` (scripts de k6, muestreador cada 10 s y resultados)."),
  P("La Figura 1 resume los dos lazos de control: el **HPA** escala la API de pedidos con la CPU de su contenedor y las solicitudes por segundo que expone la aplicación; **KEDA** escala los consumidores y el orquestador con la longitud de su cola en RabbitMQ, incluido el escalado a cero. k6 genera la carga a través del borde con un JWT real, de modo que cada pedido recorre el flujo completo de la SAGA."),
  ...figura(F("t7-figura1-escalado.png"), "Arquitectura del escalado automático de LogiAndes",
    "Generado con docs/informe/fuentes/diagramas_t7.py. Elaboración propia.", 590),

  H1("2. Paso 1 · Requests, limits y sondas"),
  P("Los requests se dimensionaron **con datos**: 6 minutos de carga moderada (15 sol/s, 5 099 solicitudes, 0 errores, p95 de 71 ms) con réplicas fijas, midiendo la CPU y la memoria de cada contenedor cada 10 s. El request de CPU de la aplicación es el **p95 medido redondeado hacia arriba**; el del sidecar se dimensionó aparte, porque gasta del orden de la aplicación. El límite de CPU es de 1 núcleo, para absorber picos sin dejar a un Pod acaparar el nodo, y el de memoria de 256 MiB (4 veces el uso observado). Los Deployments autoescalados **no declaran `replicas`**."),
  ...tabla("Dimensionamiento por servicio (carga moderada de 6 min)",
    ["Servicio", "CPU app m (media/p95)", "CPU proxy m (p95)", "Mem app MiB", "Request app", "Limit app", "Request proxy"],
    [["pedidos", "79 / 82", "72", "36", "**150m / 64Mi**", "1 / 256Mi", "75m"],
     ["orquestador", "133 / 137", "95", "48", "**150m / 64Mi**", "1 / 256Mi", "100m"],
     ["rastreo", "105 / 110", "79", "34", "**125m / 64Mi**", "1 / 256Mi", "80m"],
     ["facturación", "56 / 59", "47", "34", "**75m / 64Mi**", "1 / 256Mi", "50m"],
     ["notificaciones", "42 / 44", "40", "34", "**50m / 64Mi**", "1 / 256Mi", "50m"]],
    [1500, 1600, 1300, 1100, 1450, 1210, 1200], "Evidencias en scaling/evidencias/paso1-dimensionamiento-20261228/. Valores en k8s/base/dimensionamiento.json. Elaboración propia.", { reducir: 2 }),
  ...tabla("Tres sondas diferenciadas",
    ["Sonda", "Ruta y comprobación", "Parámetros", "Por qué"],
    [["startupProbe", "`/salud`: el proceso HTTP responde", "cada 2 s, 30 fallos (60 s)", "Cubre el arranque (sidecar, RabbitMQ) sin alargar la sonda de vida"],
     ["readinessProbe", "`/listo`: `SELECT 1` y consumidores conectados; **un pool ocupado cuenta como listo**", "cada 5 s, 3 s, 2 fallos", "Saca el Pod del balanceo si pierde sus dependencias"],
     ["livenessProbe", "`/salud`: solo el proceso; **no toca PostgreSQL ni RabbitMQ**", "cada 10 s, 5 s, 6 fallos", "Reiniciar Pods no arregla una base caída y provocaría reinicios en cascada"]],
    [1500, 3500, 1900, 2460], "Elaboración propia.", { reducir: 2 }),
  P("**Hallazgo (H3).** La primera versión de `/listo` pedía una conexión al pool; con el pool ocupado por la carga respondía 503 y **sacaba Pods del balanceo justo en el pico** (2 de 5 Pods «no listos» en la rampa). Se corrigió: el `PoolTimeout` cuenta como listo y solo un error real de la base marca no listo (imagen 1.3)."),

  H1("3. Paso 2 · HPA por CPU y por métrica personalizada"),
  P("La aplicación expone el histograma `http_server_request_duration_seconds` con `prometheus_client`; las sondas no se cuentan. Prometheus Adapter publica la tasa por Pod como `http_requests_per_second` en la API de métricas personalizadas. El HPA v2 de `pedidos` combina la CPU del **contenedor de la aplicación** (`ContainerResource`, que excluye el sidecar Envoy) y las solicitudes por segundo por Pod; Kubernetes toma la métrica que pida más réplicas. Mínimo 2 (N+1) y máximo 5, acorde con un nodo de 8 núcleos y con `max_connections = 100` de PostgreSQL."),
  ...code([
    "# scaling/plataforma/prometheus-adapter.yaml (regla)",
    "- seriesQuery: 'http_server_request_duration_seconds_count{namespace!=\"\",pod!=\"\"}'",
    "  resources: { overrides: { namespace: {resource: namespace}, pod: {resource: pod} } }",
    "  name: { matches: \"^(.*)_seconds_count$\", as: \"http_requests_per_second\" }",
    "  metricsQuery: 'sum(rate(<<.Series>>{<<.LabelMatchers>>}[1m])) by (<<.GroupBy>>)'",
    "# scaling/hpa/pedidos.yaml (configuración final)",
    "minReplicas: 2   maxReplicas: 5",
    "metrics:",
    "- type: ContainerResource  containerResource: { name: cpu, container: pedidos, target: { type: Utilization, averageUtilization: 60 } }",
    "- type: Pods  pods: { metric: { name: http_requests_per_second }, target: { type: AverageValue, averageValue: \"10\" } }",
    "behavior:",
    "  scaleUp:   { stabilizationWindowSeconds: 0,   policies: [ { type: Pods, value: 1, periodSeconds: 30 } ] }",
    "  scaleDown: { stabilizationWindowSeconds: 300, policies: [ { type: Pods, value: 1, periodSeconds: 60 } ], selectPolicy: Min }",
  ]),

  H1("4. Paso 3 · KEDA por longitud de cola y escalado a cero"),
  P("Cada consumidor tiene un `ScaledObject` con disparador `rabbitmq` en modo `QueueLength` (20 mensajes por réplica, `activationValue: 0`). Las credenciales **no están en texto plano**: un `TriggerAuthentication` toma `host`, `tls` y `ca` del Secret `keda-rabbitmq`, creado desde un archivo fuera de Git con un usuario propio de RabbitMQ (`svc-keda`, solo lectura de la API de administración). Facturación y notificaciones escalan a **0**. **Rastreo no**: atiende la consulta síncrona de seguimiento del portal y un arranque en frío de ~26 s rompería esa consulta; además registra cada cambio de estado, el evento más frecuente. El orquestador, cuello de botella observado (H7), pasó de 2 réplicas fijas a KEDA 2–3."),
  ...tabla("ScaledObjects (configuración final)",
    ["ScaledObject", "Cola", "mín.", "máx.", "Otros parámetros"],
    [["facturación", "`facturacion.entrada`", "**0**", "4", "sondeo 5 s · `cooldownPeriod` 300 s · bajada 1 Pod/30 s tras 180 s · cuenta mensajes en proceso"],
     ["notificaciones", "`notificaciones.entrada`", "**0**", "4", "ídem"],
     ["rastreo", "`rastreo.entrada`", "1", "3", "bajada 1 Pod/30 s tras 180 s"],
     ["orquestador", "`orquestador.entrada`", "2", "3", "ídem"]],
    [1500, 2100, 700, 700, 4360], "Manifiestos en scaling/keda/. Elaboración propia.", { reducir: 2 }),
  P("**Escalado a cero demostrado** (`scaling/pruebas/escalado-desde-cero.sh`): con facturación y notificaciones en 0, se crearon 5 pedidos. La consulta de la factura respondió **503** a los 2,2 s; KEDA escaló ambos servicios de 0 a 1 a los **≈ 8–9 s**; los Pods quedaron listos a los ≈ 26–28 s; los 5 pedidos pasaron a CONFIRMADO entre 26,6 y 28,0 s y la factura respondió 200 a los 26,9 s. Tras el `cooldownPeriod` ambos volvieron a 0 réplicas."),

  H1("5. Paso 4 · Pruebas de carga con k6"),
  P("Se ejecutaron los tres perfiles **a través del borde** con un JWT de cliente corporativo; cada `POST /api/pedidos` escribe el pedido y su evento en el outbox y dispara la SAGA, así que la carga genera eventos en todas las colas. k6 sale de una IP exenta del límite de tasa del borde (de lo contrario el 429 de la Tarea 6 cortaría la prueba). `load/muestreo.sh` registra **cada 10 s** réplicas deseadas y listas, Pods en Pending, colas, CPU por Pod y del nodo, y conexiones a PostgreSQL; Prometheus guarda además la p95 y los errores de k6 (remote write). Perfiles: **rampa** 5 → 45 sol/s (3× la media de 15), **pico** 15 → 60 → 15 sol/s y **sostenida** 30 sol/s durante **20 min**."),
  ...tabla("Resultados de las pruebas de escalado (Tabla 1 del enunciado)",
    ["Perfil", "Réplicas mín./máx. (listas)", "Tiempo de reacción", "p95 (ms)", "Error", "¿Oscilación? (activ./desactiv.)", "Ajuste aplicado"],
    [["Rampa", "pedidos 2/5 · fact. 0/5 · notif. 0/4 · orq. 2/2", "HPA 14 s · KEDA desde 0: 10–20 s", "10 193", "8,80 %", "**Sí**: fact. 7/7, notif. 5/5", "— (inicial)"],
     ["Pico", "pedidos 3/5 · fact. 0/5 · notif. 0/4 · orq. 2/2", "HPA 67 s", "10 068", "9,17 %", "**Sí**: 5/5 y 5/6", "—"],
     ["Sostenida", "pedidos 2/4 · fact. 0/5 · notif. 0/4 · orq. 2/2", "HPA 41 s", "1 609", "0,43 %", "**Sí**: 9/8 y 5/5", "—"],
     ["Pico (ajuste 1)", "pedidos 2/5 · fact. 0/4 · notif. 0/4 · orq. **2/3**", "HPA **28 s**", "11 521", "16,43 %", "**No**: 1/1 y 1/1", "KEDA cuenta en proceso, cooldown 300 s, orquestador con KEDA, HPA 8 sol/s y +2 Pods/15 s"],
     ["Pico (ajuste 2, final)", "pedidos 1/5 · fact. 0/4 · notif. 0/4 · orq. 2/3", "HPA 48 s", "14 694", "32,50 %", "**No**: 1/0 y 1/1", "Ajuste 1 con HPA 10 sol/s y +1 Pod/30 s"]],
    [1250, 2050, 1350, 750, 800, 1400, 1760], "p95 y error de k6 sobre toda la corrida. En todas las corridas: 0 SAGA en estado no final y 0 facturas duplicadas. Datos en load/resultados/. Elaboración propia.", { reducir: 4 }),
  ...figura(F("t7-rampa.png"), "Perfil de rampa: réplicas, p95, tasa de error y longitud de colas",
    "Muestras cada 10 s. Las gráficas de los demás perfiles están en el Anexo A. Elaboración propia.", 600),

  H1("6. Paso 5 · Análisis y ajuste"),
  P("**Capacidad del nodo (límite dominante).** Desde ~22 sol/s del flujo completo el nodo pasa del 92 % de CPU (7,4 de 8 núcleos). La aplicación usa ≈ 1,1 núcleos y los sidecars ≈ 0,7; el resto lo consumen el borde, PostgreSQL, RabbitMQ (3 nodos), Keycloak, Prometheus, el kernel y el propio k6. El HPA y KEDA **piden** réplicas y Kubernetes las **coloca** (CPU solicitada máxima 4,0 de 8, sin `FailedScheduling`), pero no hay CPU real para ellas: en un solo nodo, escalar reparte la misma CPU. Por encima de ese punto el borde responde 504 (espera 10 s), lo que explica las p95 de ~10 s. No se redujo la carga para ocultarlo, como pide el enunciado. Bajo esa saturación el `kube-controller-manager`, que ejecuta el HPA, **perdió el liderazgo** y se reinició (H5)."),
  P("**Tiempo de reacción.** HPA entre 14 y 67 s: suma de la ventana de la tasa (`[2m]`), el scrape (10 s), el ciclo del HPA (15 s) y el arranque del Pod con sidecar (≈ 20 s). Con la ventana de `[1m]` y sin estabilización de subida bajó a 28 s. KEDA activa desde 0 en 10–20 s bajo carga. **Oscilación.** Con `excludeUnacknowledged: true`, facturación y notificaciones se apagaban y encendían **5–9 veces por corrida**: los consumidores se llevan la cola a memoria (prefetch) y KEDA veía 0 mensajes listos con trabajo en curso. Contando también los mensajes en proceso y con `cooldownPeriod` de 300 s, bajó a **1 activación por corrida**. El HPA no osciló gracias a la ventana de bajada de 300 s. **Arranque en frío.** ≈ 26 s en reposo; no rompe la SAGA (límite de 300 s), pero sí la consulta síncrona de facturas, que responde 503 mientras el servicio está en cero."),
  P("**Comparación antes y después (Figura 3).** El ajuste 1 eliminó la oscilación y aceleró el HPA (67 → 28 s), pero los errores del salto subieron de 8,1 % a 28,6 %: arrancó 3 Pods de golpe más el orquestador y los consumidores, y cada arranque (Python + Envoy) roba CPU al nodo que sirve el pico. Por eso el ajuste 2 conserva KEDA y hace la subida del HPA gradual (+1 Pod cada 30 s). Sin embargo, el ajuste 2 dio 67,1 % de errores en el salto: los errores **empeoraron en cada corrida** (9,2 → 16,4 → 32,5 %) con independencia del sentido del cambio, mientras el entorno se degradaba (1 GB de swap, 1,4 GB de WAL retenido y tablas de outbox 4 veces más grandes). En la ventana base de 15 sol/s las tres corridas dieron 0 % de errores. **Conclusión honesta:** la eliminación de la oscilación y la reacción más rápida están verificadas; la mejora o el empeoramiento de los SLO bajo saturación **no es concluyente** por la deriva del entorno. La corrida de control quedó interrumpida por el plazo y está pendiente."),
  ...figura(F("t7-pico-antes-despues.png"), "Perfil de pico antes del ajuste, tras el ajuste 1 y tras el ajuste 2",
    "Elaboración propia.", 600),
  P("**ADR 0008 · estrategia de escalado.** Se registra la configuración final: HPA de pedidos 2–5 por CPU del contenedor (60 %) y 10 sol/s por Pod, subida gradual y bajada lenta; KEDA por cola para consumidores y orquestador, contando los mensajes en proceso, con `cooldownPeriod` de 300 s y escalado a cero solo donde no hay consultas síncronas. Alternativas descartadas: solo CPU (es una señal tardía para consumidores) y VPA en modo automático (reinicia Pods). Las consecuencias registradas son el tope de un nodo y la necesidad de varios nodos con Cluster Autoscaler para que el escalado añada capacidad real."),
  ...tabla("Revisión Well-Architected · pilar de eficiencia del rendimiento",
    ["ID", "Estado tras la T7", "Comentario"],
    [["PERF-1 Selección de recursos", "**Mitigado**", "Requests a partir del p95 medido, límites y proxy dimensionado"],
     ["PERF-2 Elasticidad", "**Mitigado**", "HPA en la API y KEDA por cola, con escalado a cero donde se tolera"],
     ["PERF-3 Métrica correcta", "**Mitigado**", "sol/s por Pod en la API; longitud de cola (señal adelantada) en consumidores"],
     ["PERF-4 Revisión con datos", "**Mitigado**", "Perfiles de k6 conservados en load/ para el Proyecto Final"],
     ["PERF-5 Capacidad de la plataforma", "Nuevo · Abierto → PF", "Un solo nodo: el escalado no añade CPU. Clúster de varios nodos con Cluster Autoscaler"],
     ["PERF-6 Conexiones a la BD", "Nuevo · Abierto → PF", "`max_connections = 100` (pico de 85): PgBouncer en modo transacción"],
     ["PERF-7 Plano de control", "Nuevo · Abierto → PF", "Comparte CPU con la carga y pierde el liderazgo (H5)"]],
    [2700, 2000, 4660], "Elaboración propia.", { reducir: 2 }),

  H1("7. Conclusiones"),
  P("LogiAndes ya ajusta su capacidad a la demanda con dos señales adecuadas: solicitudes por segundo para la API y longitud de cola para los consumidores, con escalado a cero donde el arranque en frío es tolerable. Las pruebas demostraron lo que el docente anticipa: en un clúster de laboratorio el límite no lo pone el autoescalador sino el nodo, y más réplicas en un nodo saturado no bajan la latencia. El ajuste con evidencia eliminó la oscilación de KEDA y aceleró el HPA; la mejora de los SLO bajo saturación no se pudo demostrar y se documenta como tal. En todas las corridas se mantuvieron 0 SAGA sin terminar y 0 facturas duplicadas. Los scripts de k6 y el tablero de Grafana se reutilizarán en el Proyecto Final, sobre un clúster de varios nodos con PgBouncer."),
];
// ======================================================================= ANEXOS
const anexos = [
  H1("Anexo A. Gráficas de los demás perfiles", { salto: true }),
  ...figura(F("t7-pico.png"), "Perfil de pico (configuración inicial)", "Elaboración propia.", 560),
  ...figura(F("t7-sostenida.png"), "Perfil sostenido, 30 sol/s durante 20 min", "Elaboración propia.", 560),
  ...figura(F("t7-pico-ajustado.png"), "Perfil de pico tras el ajuste 1", "Elaboración propia.", 560),
  ...figura(F("t7-pico-ajuste2.png"), "Perfil de pico tras el ajuste 2 (configuración final)", "Elaboración propia.", 560),
  H1("Anexo B. Hallazgos, reproducción y secretos"),
  viñeta("**H1** Agotamiento de memoria del equipo (WSL con 12 GB en 15,5 GB): primera rampa inválida; WSL limitado a 9 GB y corrida archivada en `load/resultados/invalidas/`."),
  viñeta("**H2** Cada sidecar Envoy arrancaba 8 hilos: `concurrency: 2`. **H4** La flota simulada de vehículos se agotaba: `load/nueva-jornada.sh` la libera antes de cada corrida."),
  viñeta("**H8** El histograma del servidor topa en 5 s; la p95 reportada es la del cliente k6."),
  viñeta("**Secretos:** el Secret `keda-rabbitmq` se crea con `scaling/scripts/crear-secreto-keda.sh` desde `messaging/.secretos/` (fuera de Git); el token de k6 se pasa por variable de entorno y no se guarda. Se revisaron los archivos versionados antes de etiquetar."),
  ...code([
    "bash scaling/scripts/instalar-plataforma.sh      # metrics-server, Prometheus, Adapter, Grafana, KEDA",
    "bash scaling/scripts/crear-secreto-keda.sh && kubectl apply -f scaling/keda/ -f scaling/hpa/",
    "bash load/ejecutar.sh rampa|pico|sostenida       # k6 + muestreo + exportación de Prometheus",
    "node load/tabla_resultados.js load/resultados/<corrida>",
  ]),
];
// ======================================================================= DOCUMENTO
const encabezado = new Header({ children: [new Paragraph({
  tabStops: [{ type: TabStopType.RIGHT, position: ANCHO }],
  children: [new TextRun({ text: TITULO, font: FUENTE, size: 18, italics: true, color: "555555" }),
    new TextRun({ children: ["\t", PageNumber.CURRENT], font: FUENTE, size: 20 })] })] });
const encabezadoPortada = new Header({ children: [new Paragraph({ alignment: AlignmentType.RIGHT,
  children: [new TextRun({ children: [PageNumber.CURRENT], font: FUENTE, size: 20 })] })] });
const pagina = {
  size: { width: 12240, height: 15840 },
  margin: { top: 1440, right: 1440, bottom: 1300, left: 1440, header: 600 },
  borders: { pageBorderTop: { style: BorderStyle.SINGLE, size: 12, color: VINO, space: 24 },
    pageBorderBottom: { style: BorderStyle.SINGLE, size: 12, color: VINO, space: 24 },
    pageBorderLeft: { style: BorderStyle.SINGLE, size: 12, color: VINO, space: 24 },
    pageBorderRight: { style: BorderStyle.SINGLE, size: 12, color: VINO, space: 24 } },
};
const doc = new Document({
  creator: "Jhonatan Tipan", title: TITULO, description: "Informe técnico Tarea 7 LogiAndes",
  styles: { default: { document: { run: { font: FUENTE, size: TAM } } } },
  numbering: { config: [{ reference: "vinetas", levels: [{ level: 0, format: LevelFormat.BULLET, text: "•", alignment: AlignmentType.LEFT,
    style: { paragraph: { indent: { left: 540, hanging: 270 } } } }] }] },
  sections: [
    { properties: { page: pagina, titlePage: true }, headers: { default: encabezado, first: encabezadoPortada }, children: [...portada, ...cuerpo, ...anexos] },
  ],
});
Packer.toBuffer(doc).then((b) => { fs.writeFileSync(path.join(__dirname, "Tipan_Jhonatan_Tarea7.docx"), b); console.log("docx listo"); });
