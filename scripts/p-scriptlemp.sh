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

# set -e hace que el script se pare en el primer error para no dejar la pila a medias
set -e

# con esta linea hacemos que apt no se pare a preguntarnos nada durante la instalacion
export DEBIAN_FRONTEND=noninteractive


# arreglamos la lentitud del dns en la red NAT de virtualbox-->
# cuando se piden a la vez la direccion ipv4 y la ipv6 de un nombre se pierde una respuesta y cada consulta tarda 5 segundos,
# y wp-cli se corta a los 3, asi que con "single-request-reopen" hacemos que las dos consultas se hagan de una en una
# lo guardamos como hook de dhclient para que se mantenga cuando se renueve la ip, y lo ejecutamos ya
mkdir -p /etc/dhcp/dhclient-exit-hooks.d
cat > /etc/dhcp/dhclient-exit-hooks.d/dns-de-una-en-una <<'EOF'
grep -q 'single-request-reopen' /etc/resolv.conf || echo 'options single-request-reopen' >> /etc/resolv.conf
EOF
source /etc/dhcp/dhclient-exit-hooks.d/dns-de-una-en-una


# actualizamos la lista de paquetes e instalamos los necesarios-->
# nginx (servidor web), mariadb-server (servidor de bd),
# php-fpm (procesa el php que le pasa nginx, ya que nginx no ejecuta php por si mismo) y php-cli (para wp-cli),
# las extensiones de php que pide wordpress (mysql, curl, gd, imagick, intl, mbstring, xml, zip y bcmath),
# curl y unzip (para descargas) y ufw (firewall)
apt-get update
apt-get install -y nginx mariadb-server php-fpm php-cli php-mysql php-curl php-gd php-imagick \
  php-intl php-mbstring php-xml php-zip php-bcmath curl unzip ufw


# sacamos la version de php instalada (8.2 en debian 12) para no escribirla a mano en las rutas
PHP_V=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')

# ajustamos las directivas de php en un fichero propio dentro de conf.d para no tocar el php.ini original,
# tanto para php-fpm (la web) como para la linea de comandos (cli, la usa wp-cli)-->
# upload_max_filesize (tamaño maximo de subida) y post_max_size (el tamaño del post tiene que ser igual o mayor al de subida),
# memory_limit (memoria para procesar imagenes grandes), max_execution_time (tiempo para subidas lentas)
# y date.timezone (zona horaria)
for SAPI in fpm cli; do
cat > /etc/php/$PHP_V/$SAPI/conf.d/99-wordpress.ini <<EOF
upload_max_filesize = $SUBIDA
post_max_size = $SUBIDA
memory_limit = 256M
max_execution_time = 300
date.timezone = $WP_ZONA
EOF
done

# reiniciamos php-fpm para aplicar las directivas
systemctl restart php$PHP_V-fpm


# dejamos mariadb escuchando solo en la propia maquina (127.0.0.1),
# asi nadie puede conectarse a la bd desde fuera, seguido de un reinicio de mariadb
sed -i "s/^bind-address.*/bind-address = 127.0.0.1/" /etc/mysql/mariadb.conf.d/50-server.cnf
systemctl restart mariadb


# creamos la bd (utf8mb4 que es la que usa wordpress) y un usuario que solo puede conectarse
# desde la propia maquina, dandole permisos totales solo sobre esa bd
mysql <<EOF
CREATE DATABASE IF NOT EXISTS $DB_N CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
DROP USER IF EXISTS '$DB_U'@'localhost';
CREATE USER '$DB_U'@'localhost' IDENTIFIED BY '$DB_P';
GRANT ALL PRIVILEGES ON $DB_N.* TO '$DB_U'@'localhost';
FLUSH PRIVILEGES;
EOF


# tamaño maximo de subida en nginx, lo ponemos en conf.d para que se aplique a todos los sitios
# (por defecto nginx solo deja 1 MB y daria el error "413 Request Entity Too Large")
cat > /etc/nginx/conf.d/subidas.conf <<EOF
client_max_body_size $SUBIDA;
EOF


# creamos la carpeta de wordpress (la rellena el script de wordpress)
mkdir -p $DIR_WP

# creamos el sitio http (puerto 80)-->
# root (carpeta de wordpress), index (primero busca index.php),
# try_files (si no existe el fichero o la carpeta pedida se lo pasa a index.php, asi funcionan los enlaces permanentes)
# y los .php se los pasamos a php-fpm por su socket
# cuando tengamos el certificado, el script de https lo cambia por el sitio https
cat > /etc/nginx/sites-available/wordpress <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name localhost;

    root $DIR_WP;
    index index.php index.html;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:/run/php/php$PHP_V-fpm.sock;
    }
}
EOF


# activamos nuestro sitio y desactivamos el de por defecto
# (si ya tenemos el sitio https no lo activamos, para no pisarlo al volver a lanzar este script)
rm -f /etc/nginx/sites-enabled/default
if [ ! -f /etc/nginx/sites-enabled/wordpress-ssl ]; then
    ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
fi

# para acabar pasamos un test de la configuracion y reiniciamos nginx para que se guarden los cambios
nginx -t
systemctl restart nginx


# configuramos el firewall--> ssh solo desde el host de vagrant
# y http/https desde cualquier origen (mariadb no se abre, ya que solo escucha en local)
ufw --force reset
ufw default deny incoming
ufw allow from $IP_VAGRANT to any port 22 proto tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable
