#!/bin/bash

# cargamos las variables del .env quitandole antes los finales de linea de windows (\r)
# si no existe el .env (por ejemplo nada mas clonar el repo) usamos el .env.example
ENV_F=/vagrant/scripts/.env
[ -f "$ENV_F" ] || ENV_F=/vagrant/scripts/.env.example
# set -a hace que todas las variables que cargamos se exporten solas
set -a
source <(sed 's/\r$//' "$ENV_F")
# desactivamos la importacion de variables
set +a

# set -e hace que el script se pare en el primer error para no activar https sin certificado
set -e

PHP_V=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
# ejecutamos wp-cli como el usuario de nginx (www-data) y no como root, igual que en el script de wordpress
WP="runuser -u www-data -- env WP_CLI_CACHE_DIR=/tmp/wp-cli-cache wp --path=$DIR_WP"
# nos movemos a la carpeta de wordpress, ya que www-data no puede entrar en la carpeta desde la que vagrant lanza el script
cd $DIR_WP

# rutas del certificado y de su clave privada
CERT=/etc/ssl/certs/wordpress.crt
CLAVE=/etc/ssl/private/wordpress.key


# generamos el certificado autofirmado (solo si no existe, para no cambiarlo cada vez que se relanza el script)-->
# req -x509 (crea directamente un certificado firmado por si mismo en vez de una peticion para una CA),
# nodes (la clave privada sin contraseña, si no nginx nos la pediria al arrancar),
# days (dias de validez), newkey rsa:2048 (crea a la vez una clave rsa de 2048 bits),
# keyout y out (donde se guardan la clave y el certificado),
# subj (datos del certificado sin que pregunte nada, CN=localhost)
# y addext subjectAltName (nombre alternativo, SAN), que es lo que miran hoy los navegadores
# en vez del CN, por eso lo hacemos valido para localhost y 127.0.0.1
if [ ! -f $CERT ]; then
    openssl req -x509 -nodes -days $CERT_D -newkey rsa:2048 \
      -keyout $CLAVE -out $CERT \
      -subj "/C=ES/O=$CERT_O/CN=localhost" \
      -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"
    # la clave privada solo la puede leer root
    chmod 600 $CLAVE
fi


# creamos el sitio https-->
# el puerto 80 redirige a https, no a $host, sino a la url de WP_URL (https://localhost:8443),
# ya que desde el anfitrion entramos por el 8080 y si redirigieramos al 443 del anfitrion no habria nada escuchando
# el 443 usa el certificado y http2 (activa http/2), solo con tls 1.2 y 1.3 (que son las versiones mas seguras)
# ademas escuchamos tambien en el 8443 de la propia maquina, para que desde dentro (wpscan y las
# comprobaciones de salud de wordpress) la url https://localhost:8443 funcione igual que desde el anfitrion
# (el 8443 no se abre en el firewall, solo se usa desde la propia maquina)
# el include de snippets/wp-seguridad*.conf carga las reglas que crea el script de seguridad
# (antes del refuerzo no existe ningun fichero y nginx lo ignora), va antes que el bloque de php
# porque nginx usa la primera location con expresion regular que coincide
cat > /etc/nginx/sites-available/wordpress-ssl <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name localhost;

    return 301 $WP_URL\$request_uri;
}

server {
    listen 443 ssl http2 default_server;
    listen [::]:443 ssl http2 default_server;
    listen 8443 ssl http2;
    server_name localhost;

    ssl_certificate     $CERT;
    ssl_certificate_key $CLAVE;
    ssl_protocols       TLSv1.2 TLSv1.3;

    root $DIR_WP;
    index index.php index.html;

    include snippets/wp-seguridad*.conf;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php$PHP_V-fpm.sock;
    }
}
EOF


# cambiamos del http al https
# para acabar pasando un test de la configuracion y reiniciando nginx para que se guarden los cambios
rm -f /etc/nginx/sites-enabled/wordpress
ln -sf /etc/nginx/sites-available/wordpress-ssl /etc/nginx/sites-enabled/wordpress-ssl
nginx -t
systemctl restart nginx


# configuramos wordpress para trabajar con https y no tener contenido mixto-->
# WP_HOME y WP_SITEURL (direccion del sitio y de wordpress fijadas a https en el wp-config.php)
# y FORCE_SSL_ADMIN (el inicio de sesion y el panel siempre por https)
$WP config set WP_HOME "$WP_URL"
$WP config set WP_SITEURL "$WP_URL"
$WP config set FORCE_SSL_ADMIN true --raw

# por si algun enlace o imagen se guardo con http, lo cambiamos a https en toda la bd
# (skip-columns=guid, ya que el guid es el identificador de cada entrada y no se debe cambiar)
$WP search-replace "http://localhost:8080" "$WP_URL" --all-tables --skip-columns=guid
$WP search-replace "${WP_URL/https:/http:}" "$WP_URL" --all-tables --skip-columns=guid

# el wp-config.php lo acabamos de modificar, asi que volvemos a dejar su propietario y sus permisos
chown www-data:www-data $DIR_WP/wp-config.php
chmod 640 $DIR_WP/wp-config.php
