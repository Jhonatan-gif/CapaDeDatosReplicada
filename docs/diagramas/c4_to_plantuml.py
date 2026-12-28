#!/usr/bin/env python3
"""Genera C4-PlantUML a partir de workspace.json (exportado de workspace.dsl).

workspace.dsl es la única fuente de verdad. Flujo (ver README.md de esta carpeta):
  structurizr-cli export -w workspace.dsl -f json -o build/
  python3 c4_to_plantuml.py build/workspace.json build/
  java -jar plantuml.jar -tpng build/*.puml

El exportador c4plantuml de Structurizr CLI descarta las etiquetas (SPOF/Redundante)
y no distingue sistemas externos; este script conserva ambas cosas en la leyenda.
"""
import json
import re
import sys
import unicodedata
from pathlib import Path

TAGS = {
    "SPOF": ('AddElementTag("SPOF", $bgColor="#B3261E", $borderColor="#000000", '
             '$borderThickness="3", $borderStyle=DashedLine(), '
             '$legendText="Punto único de falla (SPOF) que permanece")'),
    "Redundante": ('AddElementTag("Redundante", $borderColor="#1B7F3B", $borderThickness="4", '
                   '$legendText="Redundante (≥ 2 instancias en zonas distintas o servicio multi-AZ)")'),
}

# Textos de la leyenda en español (deben definirse antes del !include).
PRELUDE_ES = [
    '!$LEGEND_TITLE_TEXT = "Leyenda"',
    '!$PERSON_LEGEND_TEXT = "persona"',
    '!$SYSTEM_LEGEND_TEXT = "sistema de software"',
    '!$EXTERNAL_SYSTEM_LEGEND_TEXT = "sistema externo"',
    '!$SYSTEM_BOUNDARY_TYPE = "sistema de software"',
    '!$SYSTEM_BOUNDARY_LEGEND_TEXT = "límite del sistema"',
    '!$CONTAINER_LEGEND_TEXT = "contenedor"',
    '!$LEGEND_DASHED_LINE = "discontinuo"',
    '!$LEGEND_BOLD_LINE = "grueso"',
    '!$BOUNDARY_LEGEND_TEXT = "límite"',
]

# Pistas de distribución para que Graphviz produzca diagramas legibles.
LAYOUT = {
    "Contexto": [
        "Lay_R(cliente, conductor)", "Lay_R(conductor, operador)",
        "Lay_R(sri, pagos)", "Lay_R(pagos, mapas)", "Lay_R(mapas, correo)",
    ],
    "Contenedores": [
        "Lay_R(cliente, operador)", "Lay_R(operador, conductor)",
        "Lay_R(portal, idp)", "Lay_R(idp, app)",
        "Lay_R(core, rastreo)", "Lay_R(rastreo, broker)",
        "Lay_R(bdtx, cola)", "Lay_R(cola, factura)",
        "Lay_R(cache, bdgps)",
        "Lay_R(mapas, pagos)", "Lay_R(pagos, sri)", "Lay_R(sri, correo)",
    ],
}


def ident(element, index):
    """Alias estable: usa el identificador jerárquico del DSL si es posible."""
    return index[element["id"]]


def build_index(model):
    """Mapea id → alias corto según el nombre declarado en el DSL."""
    aliases = {
        "Cliente corporativo": "cliente", "Conductor": "conductor",
        "Operador de despacho": "operador",
        "SRI — Facturación electrónica": "sri", "Pasarela de pagos": "pagos",
        "Proveedor de mapas y geocodificación": "mapas",
        "Servicio de correo (Amazon SES)": "correo",
        "Plataforma logística LogiAndes": "logiandes",
        "Portal web": "portal", "App del conductor": "app",
        "Proveedor de identidad": "idp", "Balanceador de carga": "alb",
        "API Core (monolito modular)": "core", "Servicio de rastreo": "rastreo",
        "Broker MQTT": "broker", "Worker de facturación electrónica": "factura",
        "Cola de eventos": "cola", "Base de datos transaccional": "bdtx",
        "Base de datos de rastreo": "bdgps", "Caché de última posición": "cache",
        "Almacén de objetos": "objetos",
    }
    index, elements, rels = {}, {}, {}

    def slug(name):
        s = unicodedata.normalize("NFKD", name).encode("ascii", "ignore").decode()
        return re.sub(r"\W+", "_", s).strip("_").lower()

    def add(e, kind):
        index[e["id"]] = aliases.get(e["name"], slug(e["name"]))
        elements[e["id"]] = (kind, e)
        for r in e.get("relationships", []):
            rels[r["id"]] = r

    for p in model.get("people", []):
        add(p, "person")
    for s in model.get("softwareSystems", []):
        add(s, "system")
        for c in s.get("containers", []):
            add(c, "container")
    return index, elements, rels


def q(text):
    return (text or "").replace('"', "'")


def element_line(kind, e, alias):
    tags = [t.strip() for t in e.get("tags", "").split(",")]
    custom = [t for t in tags if t in TAGS]
    tag_arg = f', $tags="{"+".join(custom)}"' if custom else ""
    name, descr = q(e["name"]), q(e.get("description"))
    if kind == "person":
        return f'Person({alias}, "{name}", "{descr}"{tag_arg})'
    if kind == "system":
        macro = "System_Ext" if "Externo" in tags else "System"
        return f'{macro}({alias}, "{name}", "{descr}"{tag_arg})'
    techn = q(e.get("technology"))
    macro = "ContainerDb" if "BaseDatos" in tags else (
        "ContainerQueue" if "Cola" in tags else "Container")
    return f'{macro}({alias}, "{name}", "{techn}", "{descr}"{tag_arg})'


def render(view, kind, ws, index, elements, rels, out):
    key = view["key"]
    ids = [e["id"] for e in view["elements"]]
    lines = ["@startuml", *PRELUDE_ES, "!include C4-PlantUML/C4_Container.puml",
             "skinparam defaultFontName \"Liberation Sans\"",
             *TAGS.values(),
             f'title {q(view.get("description", key))}', ""]
    lines.append("LAYOUT_TOP_DOWN()")

    boundary_id = view.get("softwareSystemId")
    inside = [i for i in ids if elements[i][0] == "container"]
    outside = [i for i in ids if i not in inside]
    for i in outside:
        k, e = elements[i]
        lines.append(element_line(k, e, index[i]))
    if inside:
        sys_e = elements[boundary_id][1]
        lines.append(f'System_Boundary(b_{index[boundary_id]}, "{q(sys_e["name"])}") {{')
        for i in inside:
            k, e = elements[i]
            lines.append("  " + element_line(k, e, index[i]))
        lines.append("}")
    lines.append("")
    for r in view["relationships"]:
        rel = rels[r["id"]]
        lines.append(f'Rel({index[rel["sourceId"]]}, {index[rel["destinationId"]]}, '
                     f'"{q(rel.get("description"))}", "{q(rel.get("technology"))}")')
    lines.append("")
    lines.extend(LAYOUT.get(key, []))
    lines += ["", "SHOW_LEGEND()", "@enduml", ""]
    path = out / f"c4-{key.lower()}.puml"
    path.write_text("\n".join(l for l in lines if l is not None), encoding="utf-8")
    print("escrito", path)


def main():
    src, out = Path(sys.argv[1]), Path(sys.argv[2])
    ws = json.loads(src.read_text(encoding="utf-8"))
    index, elements, rels = build_index(ws["model"])
    for v in ws["views"].get("systemContextViews", []):
        render(v, "context", ws, index, elements, rels, out)
    for v in ws["views"].get("containerViews", []):
        render(v, "container", ws, index, elements, rels, out)


if __name__ == "__main__":
    main()
