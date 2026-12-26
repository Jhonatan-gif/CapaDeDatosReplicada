# RabbitMQ 4.1 (imagen oficial) con un envoltorio de arranque que:
#  - copia la cookie de Erlang desde un secreto de Docker con permisos 400
#    (los montajes de Windows no permiten fijar el propietario ni el modo);
#  - copia los certificados del nodo con propietario rabbitmq y modo 600;
#  - escribe el usuario administrador inicial desde un secreto (no hay guest).
FROM rabbitmq:4.1.8-management
COPY entrypoint-logiandes.sh /usr/local/bin/entrypoint-logiandes.sh
RUN chmod 755 /usr/local/bin/entrypoint-logiandes.sh
ENTRYPOINT ["/usr/local/bin/entrypoint-logiandes.sh"]
CMD ["rabbitmq-server"]
