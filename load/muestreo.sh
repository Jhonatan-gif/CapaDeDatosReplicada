#!/usr/bin/env bash
# Muestreo cada 10 s durante una prueba (independiente de Prometheus):
# hora · réplicas listas/deseadas por servicio · métricas actuales del HPA de pedidos ·
# Pods Pending · conexiones abiertas en PostgreSQL.   uso: bash load/muestreo.sh <archivo.tsv>
export MSYS_NO_PATHCONV=1
SAL="$1"; K="kubectl --context kind-logiandes"
echo -e "ts\thora\tpedidos\trastreo\tfacturacion\tnotificaciones\torquestador\thpa_pedidos\tpods_pending\tconexiones_pg" > "$SAL"
while true; do
  T=$(date +%s)
  F=$($K -n logiandes get deploy,hpa,pods -o json 2>/dev/null | node -e '
    let s="";process.stdin.on("data",d=>s+=d).on("end",()=>{try{const j=JSON.parse(s).items;
    const d=n=>{const x=j.find(i=>i.kind==="Deployment"&&i.metadata.name===n);return x?`${x.status.readyReplicas||0}/${x.spec.replicas}`:"-"};
    const h=j.find(i=>i.kind==="HorizontalPodAutoscaler"&&i.metadata.name==="pedidos");
    let hs="-";if(h){const m=(h.status.currentMetrics||[]).map(c=>c.type==="ContainerResource"?`cpu=${c.containerResource.current.averageUtilization}%`:c.type==="Pods"?`rps=${(+c.pods.current.averageValue.replace(/m$/,"")/(c.pods.current.averageValue.endsWith("m")?1000:1)).toFixed(1)}`:c.type).join(",");hs=`${h.status.desiredReplicas}[${m}]`}
    const p=j.filter(i=>i.kind==="Pod"&&i.status.phase==="Pending").length;
    console.log([d("pedidos"),d("rastreo"),d("facturacion"),d("notificaciones"),d("orquestador"),hs,p].join("\t"))}catch(e){console.log("-\t-\t-\t-\t-\t-\t-")}})')
  PG=$(for n in pg1 pg2 pg3; do docker exec -u postgres $n psql -h /var/run/postgresql -Atc "select count(*) from pg_stat_activity where backend_type='client backend' and not pg_is_in_recovery()" 2>/dev/null; done | sort -n | tail -1)
  echo -e "$T\t$(date -d @$T +%T 2>/dev/null || date +%T)\t$F\t$PG" >> "$SAL"
  sleep $(( 10 - ( $(date +%s) - T ) > 0 ? 10 - ( $(date +%s) - T ) : 1 ))
done
