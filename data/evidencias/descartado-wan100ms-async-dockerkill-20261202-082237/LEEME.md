# Corrida descartada

Asíncrono con réplicas a 100 ms, caída con `docker kill` simple: dio 0 escrituras perdidas aunque había 880 bytes de WAL sin enviar.
Motivo: el `docker kill` no destruye la red al instante y los paquetes en cola alcanzan a llegar a las réplicas.
No representa la caída abrupta de una VM, así que se repitió descartando el WAL en vuelo (wan100ms-failover-async-20261202-082624).
