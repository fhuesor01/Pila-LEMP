# Pila LEMP

# Índice

- Introducción y arquitectura
    - Máquina
    - Seguridad
    - Estructura de archivos
    - Diferencias con el enunciado
    - Despliegue
- Vagrantfile
- Aprovisionamiento LEMP
- Aprovisionamiento WordPress
- Aprovisionamiento HTTPS
- Aprovisionamiento WPScan
- Aprovisionamiento Seguridad
- Comprobaciones
    - Máquina y pila LEMP
    - WordPress
    - HTTPS
    - Seguridad
    - Auditoría con WPScan
- Incidencias
- Bibliografía
- Screencast

---

# Introducción y arquitectura

---

En esta práctica desplegamos el CMS WordPress sobre una pila LEMP en una única máquina, automatizando todo el proceso mediante scripts de bash, de forma que con un solo `vagrant up` la aplicación queda funcionando sin hacer nada a mano. Además, servimos la web por HTTPS con un certificado autofirmado y HTTP/2, reforzamos su seguridad y la auditamos con WPScan antes y después del refuerzo. Al igual que en las prácticas anteriores, la máquina es una Debian 12 creada con Vagrant (proveedor VirtualBox).

- **L**inux: Debian 12 (Bookworm), con el box `debian/bookworm64`.
- **E** (Nginx, que se pronuncia “engine-x”): servidor web, que sirve WordPress por HTTPS con HTTP/2 y redirige a HTTPS todo lo que llega por HTTP.
- **M**ariaDB: base de datos, que solo escucha en la propia máquina.
- **P**HP-FPM: procesa el PHP que le pasa Nginx, con las extensiones que necesita WordPress.
- **WordPress**: instalado y configurado por completo con WP-CLI, sin pasar por el asistente del navegador.
- **HTTPS**: certificado autofirmado generado con OpenSSL, válido para `localhost` gracias a su nombre alternativo (SAN).
- **WPScan**: escáner de seguridad de WordPress, que pasamos antes y después de reforzar la instalación.

## Máquina

| Máquina | Función | Puertos (anfitrión → máquina) | RAM / CPU | Internet |
| --- | --- | --- | --- | --- |
| lempfeli | Nginx + PHP-FPM + MariaDB + WordPress + WPScan | 8080 → 80 y 8443 → 443 | 2 GB / 2 | Sí (NAT) |

```
                    Navegador del anfitrión
        http://localhost:8080          https://localhost:8443
                  │  (redirige a HTTPS)            │
                  ▼                                ▼
        ┌───────────────────────────────────────────┐
        │                 lempfeli                  │ ── NAT ──▶ Internet (paquetes, WP-CLI,
        │     80 (HTTP)  /  443 (HTTPS + HTTP/2)    │            WordPress, temas, plugins y WPScan)
        │   Nginx + PHP-FPM + MariaDB (127.0.0.1)   │
        │            WordPress + WPScan             │
        └───────────────────────────────────────────┘
```

- Al ser una sola máquina, la base de datos está en el mismo servidor que la web, por lo que MariaDB solo escucha en `127.0.0.1` y el usuario de la BD (`wp_user`) solo puede conectarse desde `localhost` y solo tiene permisos sobre la BD `wordpress`.
- Tal y como pide el enunciado, a la máquina se accede por los puertos mapeados (8080 y 8443) y no por una IP fija. Por eso la redirección de HTTP a HTTPS apunta a `https://localhost:8443` y no al puerto 443.
- La máquina mantiene la salida a Internet, ya que la necesita para descargar los paquetes, WP-CLI, WordPress, el tema, los plugins y WPScan.
- Vagrant añade a la máquina un adaptador NAT que usa para conectarse por SSH; por eso en el firewall permitimos el puerto 22 solo desde `10.0.2.2` (la IP desde la que llega Vagrant).

## Seguridad

La máquina tiene su propio firewall con `ufw`, que deniega todo el tráfico entrante por defecto y solo permite lo necesario—>

| Puerto | Origen permitido |
| --- | --- |
| 22 (SSH) | 10.0.2.2 (Vagrant) |
| 80 (HTTP) y 443 (HTTPS) | Cualquiera |
| 3306 (MariaDB) | Ninguno (solo escucha en local) |
| 8443 (HTTPS interno) | Ninguno (solo se usa desde la propia máquina) |

Además, en la parte de la aplicación—>

- El usuario administrador de WordPress no se llama `admin`, y las tablas usan el prefijo `feli_` en vez del de por defecto (`wp_`).
- WP-CLI se ejecuta siempre como el usuario de Nginx (`www-data`) y no como root, y los permisos son 755 en las carpetas, 644 en los ficheros y 640 en el `wp-config.php`.
- El aprovisionamiento de seguridad oculta las versiones de Nginx, PHP y WordPress, prohíbe editar temas y plugins desde el panel, limita los intentos de inicio de sesión y bloquea los ficheros y rutas que dan información o que no se usan.

## Estructura de archivos

```
.
├── Vagrantfile
├── scripts/
│   ├── .env.example
│   ├── p-scriptlemp.sh
│   ├── p-scriptwordpress.sh
│   ├── p-scripthttps.sh
│   ├── p-scriptwpscan.sh
│   └── p-scriptseguridad.sh
└── wpscan/
    ├── wpscan-antes.txt
    └── wpscan-despues.txt
```

- `Vagrantfile`: define la máquina (box, hostname, puertos, recursos y scripts de aprovisionamiento), además de leer el token de WPScan de la variable de entorno.
- `scripts/.env.example`: todas las variables que usan los scripts (BD, sitio, usuarios, certificado y límite de inicios de sesión), con valores de ejemplo.
- `scripts/p-scriptlemp.sh`: pila LEMP, directivas de PHP, BD y usuario, límite de subida de Nginx, sitio HTTP y firewall.
- `scripts/p-scriptwordpress.sh`: instalación y configuración de WordPress con WP-CLI (idioma, zona horaria, enlaces permanentes, tema, plugins, usuarios, contenido y permisos).
- `scripts/p-scripthttps.sh`: certificado autofirmado, sitio HTTPS con HTTP/2 y redirección, y configuración de WordPress para trabajar con HTTPS.
- `scripts/p-scriptwpscan.sh`: instalación de WPScan y escaneo de WordPress (se ejecuta antes y después del refuerzo).
- `scripts/p-scriptseguridad.sh`: refuerzo de la seguridad de Nginx, PHP y WordPress.
- `wpscan/`: resultados de los dos escaneos de WPScan.

> Las credenciales del `.env.example` son de ejemplo para un entorno local. El `.env` con las contraseñas reales nunca se sube al repositorio, y si no existe, los scripts usan el `.env.example` para que el despliegue funcione nada más clonar. El token de WPScan tampoco se escribe en ningún archivo, se lee de una variable de entorno.
> 

## Diferencias con el enunciado

| Enunciado | Nuestra práctica |
| --- | --- |
| Scripts `provision/lemp.sh`, `provision/wordpress.sh` y `provision/https.sh` | Scripts `scripts/p-scriptlemp.sh`, `scripts/p-scriptwordpress.sh` y `scripts/p-scripthttps.sh`, manteniendo los nombres de nuestras prácticas anteriores |
| Fichero `.env` con todas las variables | `scripts/.env`, y si no existe, `scripts/.env.example` |
| Pasar WPScan antes y después del refuerzo | Lo pasa automáticamente el `vagrant up` con `scripts/p-scriptwpscan.sh`, guardando los resultados en la carpeta `wpscan` |
| Reforzar la instalación | Script propio de aprovisionamiento, `scripts/p-scriptseguridad.sh` |
| Limitar los intentos de inicio de sesión con un plugin o con fail2ban | Plugin Limit Login Attempts Reloaded, ya que con los puertos mapeados todo el tráfico del anfitrión llega desde `10.0.2.2`, la misma IP que usa `vagrant ssh`, y fail2ban también nos bloquearía el SSH |

## Despliegue

Si queremos usar nuestras propias contraseñas, copiamos el `.env.example` como `.env` y las cambiamos (si no, se usan las de ejemplo). Como el token de WPScan no queremos escribirlo en ningún archivo, lo exportamos como variable de entorno en la misma ventana de PowerShell desde la que hacemos el `vagrant up`—>

```powershell
copy scripts\.env.example scripts\.env
$env:WPSCAN_TOKEN = "token_de_wpscan"
vagrant up
```

El `vagrant up` ejecuta en orden los aprovisionamientos `lemp`, `wordpress`, `https`, `wpscan-antes`, `seguridad` y `wpscan-despues`. Si no exportamos el token, WPScan se pasa igual, pero sin mostrar las vulnerabilidades conocidas. Si algún aprovisionamiento falla, podemos volver a lanzarlo por su nombre sin destruir la máquina—>

```powershell
vagrant provision --provision-with seguridad,wpscan-despues
```

Una vez acabado, WordPress está disponible en [https://localhost:8443](https://localhost:8443) (también entrando por [http://localhost:8080](http://localhost:8080), que redirige a HTTPS), y los resultados de WPScan quedan en la carpeta `wpscan` del proyecto. Al ser un certificado autofirmado, el navegador nos avisa la primera vez y tenemos que aceptarlo.

---

# Vagrantfile

---

En el principio del vagrantfile, tenemos variables necesarias para el funcionamiento de este (el resto de variables están en scripts/.env)—>

![imagen.png](img/imagen.png)

Con estas variables ya definidas pasamos a la configuración de la máquina, esta usará el box oficial de Debian 12 (Bookworm)—>

![imagen.png](img/imagen%201.png)

Lo siguiente que estaremos configurando sera el nombre de la maquina y el reenvío de puertos—>

![imagen.png](img/imagen%202.png)

Pasamos  a darle las características de nombre RAM y CPUs a la maquina—>

![imagen.png](img/imagen%203.png)

Ahora pasamos al aprovisionamiento, empezando con el aprovisionamiento LEMP, seguido del de WordPress y HTTPS—>

![imagen.png](img/imagen%204.png)

Pasamos por primera vez el script de aprovisionamiento de wpscan (que este nos genera dentro de la carpeta “wpscan”, un txt con la información de este), pasándole las variables de “FASE” para indicar que es un escaneo pre-seguridad, y el token de wpscan—>

![imagen.png](img/imagen%205.png)

Y por ultimo pasamos el aprovisionamiento de seguridad para acabar pasando otra vez el de wpscan (esta vez en “FASE” después, para que nos genere otro txt distinto, post-seguridad)—>

![imagen.png](img/imagen%206.png)

---

# Aprovisionamiento LEMP

---

En nuestro script de aprovisionamiento de la pila LEMP, el cual estará dentro de la carpeta “scripts”, como bien podemos ver en la ruta que especificamos en el vagrantfile, empezaremos cargando las variables del archivo “.env” (y si este no existe, las del “.env.example”), seguido de arreglar la lentitud del DNS en la red NAT de VirtualBox para que WP-CLI no se corte al descargar, con esto ya actualizamos la lista de paquetes y descargamos los paquetes necesarios (Nginx, MariaDB, PHP-FPM con las extensiones que necesita Wordpress...), con los paquetes ya descargados ajustamos las directivas de PHP en un fichero propio (“99-wordpress.ini”) para no tocar el “php.ini” original, tanto para PHP-FPM como para la línea de comandos (la que usa WP-CLI), dejamos MariaDB escuchando solo en la propia máquina y creamos la BD y el usuario a través del cual se va a conectar WordPress (este solo puede conectarse desde la propia máquina y solo tiene permisos sobre su BD), seguimos subiendo el tamaño máximo de subida de Nginx a 64 MB, creamos la carpeta de Wordpress y el sitio HTTP (este se cambiara por el sitio HTTPS en su aprovisionamiento), activamos nuestro sitio y desactivamos el de por defecto, pasando un test de la configuración y reiniciando Nginx, para acabar configurando el firewall, en el cual solo estaremos permitiendo la conexión por ssh desde nuestra IP de vagrant y desde cualquier origen por los puertos 80 y 443 para HTTP y HTTPS—>

```bash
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
```

---

# Aprovisionamiento WordPress

---

En nuestro script de aprovisionamiento de WordPress, el cual estará dentro de la carpeta “scripts”, como bien podemos ver en la ruta que especificamos en el vagrantfile, empezaremos cargando las variables del archivo “.env”, seguido de descargar WP-CLI (la herramienta de línea de comandos de WordPress), el cual ejecutaremos siempre como el usuario de Nginx (www-data) y no como root, por lo que le damos a este usuario la carpeta de WordPress, a continuación comprobamos si WordPress ya está instalado para poder volver a lanzar el script sin romper nada, si no lo está lo descargamos en español (y si el paquete en español todavía no está publicado, en inglés, como podemos ver en las incidencias), creamos el “wp-config.php” con los datos de la BD y el prefijo de tablas “feli_”, y lo instalamos sin pasar por el asistente del navegador, con un administrador que no se llama admin, con WordPress ya instalado activamos el idioma español y la zona horaria de Madrid, ponemos los enlaces permanentes con el nombre de la entrada, instalamos y activamos el tema astra y los plugins Classic Editor y Classic Widgets, creamos los tres usuarios con los roles de editor, autor y colaborador, seguimos creando una pagina y dos entradas (la segunda firmada por el usuario autor), solo la primera vez que se instala para no duplicarlas, para acabar dejando como propietario de los archivos al usuario de Nginx, con permisos 755 en las carpetas, 644 en los ficheros y 640 en el “wp-config.php”—>

```bash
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

# set -e hace que el script se pare en el primer error
set -e

# descargamos wp-cli (herramienta de linea de comandos de wordpress) y lo dejamos como comando "wp"
curl -fsSL -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
chmod +x /usr/local/bin/wp

# para no repetir las opciones en cada comando-->
# runuser -u www-data (ejecutamos wp-cli como el usuario de nginx y no como root, asi el codigo de wordpress
# no se ejecuta con permisos de root y los ficheros que crea ya son suyos),
# WP_CLI_CACHE_DIR (la carpeta personal de www-data es /var/www y no puede escribir en ella, asi que
# la cache de wp-cli la dejamos en tmp) y path (carpeta donde esta wordpress)
WP="runuser -u www-data -- env WP_CLI_CACHE_DIR=/tmp/wp-cli-cache wp --path=$DIR_WP"
# nos movemos a la carpeta de wordpress, ya que www-data no puede entrar en la carpeta desde la que vagrant lanza el script
cd $DIR_WP

# la carpeta de wordpress tiene que ser del usuario de nginx para que wp-cli pueda descargar wordpress en ella
chown www-data:www-data $DIR_WP

# solo instalamos wordpress si no esta ya instalado, asi el script se puede volver a lanzar sin romper nada
if ! $WP core is-installed 2>/dev/null; then

    # descargamos wordpress ya en español
    # cuando sale una version nueva de wordpress, el paquete en español tarda unos dias en publicarse
    # y wp-cli da el error "The requested locale (es_ES) was not found", asi que en ese caso
    # descargamos la version en ingles y el español lo instalamos despues como paquete de idioma
    if ! $WP core download --locale=$WP_IDIOMA --force; then
        echo "AVISO--> no hay paquete de wordpress en $WP_IDIOMA, se descarga en ingles y se instala el idioma despues"
        $WP core download --force
        DESCARGA_INGLES=1
    fi

    # creamos el wp-config.php con los datos de la bd que creo el script de lemp-->
    # dbname, dbuser, dbpass y dbhost (datos de la bd), locale (idioma)
    # y dbprefix (prefijo de las tablas, no usamos el de por defecto "wp_" para que sea mas dificil atacar la bd)
    $WP config create --dbname="$DB_N" --dbuser="$DB_U" --dbpass="$DB_P" --dbhost=localhost \
      --locale=$WP_IDIOMA --dbprefix=feli_ --force

    # instalamos wordpress sin pasar por el asistente del navegador-->
    # url (direccion del sitio, ya con https y el puerto 8443), title (titulo con nuestro nombre),
    # admin_* (datos del administrador, que no se llama admin) y skip-email (no intenta mandar el correo de bienvenida)
    $WP core install --url="$WP_URL" --title="$WP_T" \
      --admin_user="$ADMIN_U" --admin_password="$ADMIN_P" --admin_email="$ADMIN_E" --skip-email

    INSTALACION_NUEVA=1
fi

# idioma y zona horaria-->
# instalamos y activamos el español para el sitio y el panel, y ponemos la zona horaria de madrid
# (si la traduccion de la ultima version todavia no esta publicada avisamos, pero no paramos el despliegue)
if ! $WP language core install $WP_IDIOMA --activate; then
    echo "AVISO--> no se ha podido instalar el idioma $WP_IDIOMA, wordpress se queda en ingles"
fi
$WP option update timezone_string "$WP_ZONA"

# enlaces permanentes con el nombre de la entrada (/%postname%/)
# (en nginx no hace falta .htaccess, lo resuelve el try_files del sitio)
$WP rewrite structure '/%postname%/'
$WP rewrite flush

# instalamos y activamos un tema distinto del que trae por defecto
$WP theme install $WP_TEMA --activate

# instalamos y activamos dos plugins-->
# classic-editor (editor clasico de entradas) y classic-widgets (pantalla clasica de widgets),
# los dos son oficiales del equipo de wordpress y funcionan con el php 8.2 de debian 12
$WP plugin install classic-editor classic-widgets --activate

# creamos los tres usuarios con sus roles (editor, autor y colaborador)
# si el usuario ya existe no lo volvemos a crear
crear_usuario() {
    # $1 usuario, $2 correo, $3 rol, $4 contraseña, $5 nombre a mostrar
    if ! $WP user get "$1" >/dev/null 2>&1; then
        $WP user create "$1" "$2" --role="$3" --user_pass="$4" --display_name="$5"
    fi
}
crear_usuario "$EDITOR_U" "$EDITOR_E" editor      "$EDITOR_P" "Editor de Feli"
crear_usuario "$AUTOR_U"  "$AUTOR_E"  author      "$AUTOR_P"  "Autor de Feli"
crear_usuario "$COLAB_U"  "$COLAB_E"  contributor "$COLAB_P"  "Colaborador de Feli"

# creamos el contenido solo la primera vez que se instala wordpress, para no duplicarlo al relanzar el script-->
# una pagina y dos entradas (la segunda la firma el usuario autor)
if [ "${INSTALACION_NUEVA:-0}" = "1" ]; then
    # si wordpress se descargo en ingles, su contenido de ejemplo ("Hello world!", "Sample Page"
    # y "Privacy Policy") esta en ingles, asi que lo borramos y nos quedamos solo con el nuestro
    if [ "${DESCARGA_INGLES:-0}" = "1" ]; then
        for SLUG in hello-world sample-page privacy-policy; do
            ID=$($WP post list --post_type=post,page --post_status=any --name=$SLUG --format=ids)
            if [ -n "$ID" ]; then
                $WP post delete $ID --force
            fi
        done
    fi

    $WP post create --post_type=page --post_status=publish --post_title="Sobre mí" \
      --post_content="Soy Feli, alumno de 2.º de ASIR. Esta web está desplegada con Vagrant sobre una pila LEMP."

    $WP post create --post_type=post --post_status=publish --post_title="Bienvenidos a mi WordPress" \
      --post_content="Primera entrada creada desde el script de aprovisionamiento con WP-CLI."

    AUTOR_ID=$($WP user get "$AUTOR_U" --field=ID)
    $WP post create --post_type=post --post_status=publish --post_author=$AUTOR_ID \
      --post_title="Cómo he desplegado esta web" \
      --post_content="Nginx, PHP-FPM y MariaDB en Debian 12, todo instalado y configurado con un vagrant up."
fi

# propietario y permisos-->
# el usuario de nginx (www-data) es el propietario, las carpetas con 755, los ficheros con 644
# y el wp-config.php con 640 (tiene la contraseña de la bd, asi el resto de usuarios no puede leerlo)
chown -R www-data:www-data $DIR_WP
find $DIR_WP -type d -exec chmod 755 {} \;
find $DIR_WP -type f -exec chmod 644 {} \;
chmod 640 $DIR_WP/wp-config.php
```

---

# Aprovisionamiento HTTPS

---

En nuestro script de aprovisionamiento de HTTPS, el cual estará dentro de la carpeta “scripts”, como bien podemos ver en la ruta que especificamos en el vagrantfile, empezaremos cargando las variables del archivo “.env”, seguido de generar con OpenSSL el certificado autofirmado válido para localhost y 127.0.0.1 (con nombre alternativo, SAN), solo si no existe ya, para no cambiarlo cada vez que se relanza el script, a continuación creamos el sitio HTTPS, en el cual el puerto 80 redirige a “https://localhost:8443” (el puerto del anfitrión, ya que si redirigiéramos al 443 del anfitrión no habría nada escuchando) y el 443 sirve WordPress con el certificado, HTTP/2 y solo TLS 1.2 y 1.3, además de escuchar en el 8443 de la propia máquina para que desde dentro (wpscan) la dirección de WordPress funcione igual que desde el anfitrión, y de cargar las reglas que crea después el script de seguridad, cambiamos del sitio HTTP al HTTPS pasando un test de la configuración y reiniciando Nginx, configuramos WordPress para trabajar con HTTPS fijando su dirección en el “wp-config.php” y forzando el HTTPS en el panel de administración, cambiamos en la BD cualquier enlace o imagen que se hubiese guardado con HTTP para no tener contenido mixto, para acabar volviendo a dejar el propietario y los permisos del “wp-config.php”—>

```bash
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
```

---

# Aprovisionamiento WPScan

---

En nuestro script de aprovisionamiento de WPScan, el cual estará dentro de la carpeta “scripts”, como bien podemos ver en la ruta que especificamos en el vagrantfile, y que se ejecuta dos veces (antes y después del refuerzo de seguridad, lo indicamos con la variable “FASE”), empezaremos cargando las variables del archivo “.env”, seguido de instalar WPScan solo si no está ya instalado (al estar hecho en Ruby se instala como gema, por lo que antes instalamos Ruby y lo necesario para compilar sus dependencias), actualizamos su base de datos local, comprobamos si tenemos el token de la API (si lo tenemos, WPScan nos muestra también las vulnerabilidades conocidas), creamos la carpeta “wpscan” si no existe, la cual está compartida con el anfitrión, para acabar pasando WPScan contra nuestro WordPress buscando usuarios, plugins, temas, copias de seguridad del “wp-config.php” y exportaciones de la BD, sin comprobar el certificado (ya que es autofirmado) y borrando antes su caché, guardando el resultado en “wpscan-antes.txt” o “wpscan-despues.txt” según la fase—>

```bash
#!/bin/bash

# este script se ejecuta dos veces desde el vagrantfile, con la variable FASE-->
# "antes" (antes de reforzar la instalacion) y "despues" (despues del refuerzo)
# el resultado se guarda en la carpeta wpscan del proyecto, que esta compartida con el anfitrion (/vagrant)

# cargamos las variables del .env quitandole antes los finales de linea de windows (\r)
# si no existe el .env (por ejemplo nada mas clonar el repo) usamos el .env.example
ENV_F=/vagrant/scripts/.env
[ -f "$ENV_F" ] || ENV_F=/vagrant/scripts/.env.example
# set -a hace que todas las variables que cargamos se exporten solas
set -a
source <(sed 's/\r$//' "$ENV_F")
# desactivamos la importacion de variables
set +a

# set -e hace que el script se pare si falla la instalacion de wpscan
set -e
export DEBIAN_FRONTEND=noninteractive

# instalamos wpscan solo si no esta ya instalado (la segunda vez ya lo esta)-->
# wpscan esta hecho en ruby y se instala como gema, por eso necesitamos
# ruby y ruby-dev, build-essential (compilador para las gemas que lo necesitan),
# libcurl4-openssl-dev (wpscan hace las peticiones con libcurl) y zlib1g-dev y liblzma-dev (para nokogiri)
if ! command -v wpscan >/dev/null; then
    apt-get update
    apt-get install -y ruby ruby-dev build-essential libcurl4-openssl-dev zlib1g-dev liblzma-dev
    # no-document (no instala la documentacion de las gemas, asi tarda menos)
    gem install wpscan --no-document
fi

# actualizamos la base de datos local de wpscan (listas de plugins, temas y ficheros a buscar)
wpscan --update

# si tenemos token de la api lo usamos, asi wpscan nos dice tambien las vulnerabilidades conocidas
if [ -n "${WPSCAN_TOKEN:-}" ]; then
    TOKEN_OPC="--api-token $WPSCAN_TOKEN"
    echo "wpscan--> con token de la api (se listan vulnerabilidades)"
else
    TOKEN_OPC=""
    echo "wpscan--> sin token de la api (no se listan vulnerabilidades)"
fi

# creamos la carpeta si no existe y guardamos la ruta del fichero de resultado
mkdir -p /vagrant/wpscan
SALIDA=/vagrant/wpscan/wpscan-$FASE.txt

# wpscan devuelve un codigo distinto de 0 cuando encuentra vulnerabilidades,
# asi que desactivamos el set -e para que no se pare el aprovisionamiento por eso
set +e
# pasamos wpscan contra nuestro wordpress-->
# url (la misma direccion que desde el anfitrion, por eso nginx escucha tambien en el 8443 de la maquina),
# disable-tls-checks (no comprueba el certificado, ya que es autofirmado y no lo firma ninguna CA),
# clear-cache (borra la cache de wpscan, que guarda las respuestas 10 minutos y en el segundo escaneo
# nos devolveria las del primero, de antes del refuerzo),
# enumerate (que busque) u (usuarios), p (plugins populares), t (temas populares),
# cb (copias de seguridad del wp-config) y dbe (exportaciones de la bd),
# plugins-detection mixed (ademas de mirar el html prueba las rutas de los plugins, para encontrar mas),
# format cli-no-colour (sin colores, para que el fichero se lea bien)
# y con tee lo vemos por pantalla y a la vez lo guardamos en el fichero
wpscan --url "$WP_URL/" --disable-tls-checks --clear-cache \
  --enumerate u,p,t,cb,dbe --plugins-detection mixed \
  --format cli-no-colour $TOKEN_OPC | tee $SALIDA
set -e

echo "resultado de wpscan ($FASE)--> wpscan/wpscan-$FASE.txt"
```

---

# Aprovisionamiento Seguridad

---

En nuestro script de aprovisionamiento de seguridad, el cual estará dentro de la carpeta “scripts”, como bien podemos ver en la ruta que especificamos en el vagrantfile, empezaremos cargando las variables del archivo “.env”, seguido de ocultar la versión de Nginx y la de PHP, creamos un fichero con las reglas de seguridad de Nginx que carga el sitio HTTPS (devolver un 404 en los ficheros que dan información, bloquear “xmlrpc.php”, “wp-cron.php” desde fuera, “install.php” y “upgrade.php”, los “.php” dentro de “uploads”, y los ficheros ocultos, además de añadir cabeceras de seguridad), pasamos un test de la configuración y reiniciamos Nginx y PHP-FPM, ya en Wordpress prohibimos editar temas y plugins desde el panel, cambiamos el cron de WordPress por el cron del sistema, eliminamos los ficheros que dan información innecesaria (“readme.html”, “license.txt”...), borramos los plugins y temas que no usamos, actualizamos el núcleo, los plugins y los temas (si algo no se puede actualizar solo avisamos, como podemos ver en las incidencias), instalamos y configuramos el plugin Limit Login Attempts Reloaded para limitar los intentos de inicio de sesión, cambiamos el slug del administrador para que no se vea su usuario en la URL, creamos un plugin “mu” que oculta la versión de WordPress y evita que se puedan sacar los usuarios por la API REST, por “?author=N” y por el sitemap, para acabar volviendo a dejar el propietario y los permisos correctos, ya que hemos creado y actualizado ficheros—>

```bash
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

# set -e hace que el script se pare en el primer error
set -e

PHP_V=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
# ejecutamos wp-cli como el usuario de nginx (www-data) y no como root, igual que en el script de wordpress
WP="runuser -u www-data -- env WP_CLI_CACHE_DIR=/tmp/wp-cli-cache wp --path=$DIR_WP"
# nos movemos a la carpeta de wordpress, ya que www-data no puede entrar en la carpeta desde la que vagrant lanza el script
cd $DIR_WP

# --- nginx y php

# ocultamos la version de nginx en las cabeceras y en las paginas de error
# (en el nginx.conf de debian viene la linea "server_tokens off" comentada, asi que la descomentamos)
sed -i 's/#\s*server_tokens off;/server_tokens off;/' /etc/nginx/nginx.conf

# ocultamos la version de php (quita la cabecera "X-Powered-By: PHP/8.2...")
cat > /etc/php/$PHP_V/fpm/conf.d/99-seguridad.ini <<EOF
expose_php = Off
EOF

# reglas de seguridad de nginx para wordpress, en un snippet que carga el sitio https-->
# readme.html, license.txt, licencia.txt y wp-config-sample.php (dan informacion, devolvemos 404 aunque una actualizacion los vuelva a crear),
# xmlrpc.php (lo usan para ataques de fuerza bruta y no lo necesitamos),
# wp-cron.php (solo desde la propia maquina, ya que lo ejecuta el cron del sistema),
# install.php y upgrade.php (ya no hacen falta y muestran la version en sus css),
# .php dentro de uploads (asi no se puede ejecutar un php que alguien consiga subir),
# ficheros ocultos (.git, .env, .htaccess...),
# y cabeceras de seguridad-->
# X-Frame-Options (para que no nos metan en un iframe),
# X-Content-Type-Options (que el navegador no sepa el tipo de fichero) y Referrer-Policy
# (no ponemos HSTS, ya que con localhost el navegador lo aplicaria a cualquier web local que tengamos)
cat > /etc/nginx/snippets/wp-seguridad.conf <<'EOF'
location ~* ^/(readme\.html|license\.txt|licencia\.txt|wp-config-sample\.php)$ {
    return 404;
}

location = /xmlrpc.php {
    deny all;
}

location = /wp-cron.php {
    allow 127.0.0.1;
    deny all;
}

location ~* ^/wp-admin/(install|upgrade)\.php$ {
    deny all;
}

location ~* ^/wp-content/uploads/.*\.php$ {
    deny all;
}

location ~ /\.(?!well-known) {
    deny all;
}

fastcgi_hide_header X-Powered-By;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
EOF

# pasamos un test de la configuracion y reiniciamos nginx y php-fpm para aplicar los cambios
nginx -t
systemctl restart nginx php$PHP_V-fpm

# --- wordpress

# prohibimos editar temas y plugins desde el panel (desaparece el editor de ficheros)
$WP config set DISALLOW_FILE_EDIT true --raw

# desactivamos el cron de wordpress que se lanza con las visitas (wp-cron.php)
# y lo ejecutamos con el cron del sistema cada 5 minutos como el usuario de nginx
$WP config set DISABLE_WP_CRON true --raw
cat > /etc/cron.d/wordpress <<EOF
*/5 * * * * www-data /usr/local/bin/wp --path=$DIR_WP cron event run --due-now >/dev/null 2>&1
EOF

# eliminamos los ficheros que dan informacion innecesaria (version de wordpress, licencia...)
rm -f $DIR_WP/readme.html $DIR_WP/license.txt $DIR_WP/licencia.txt $DIR_WP/wp-config-sample.php

# borramos los plugins que trae wordpress y no usamos (hello y akismet)
# y los temas por defecto que no usamos, dejando twentytwentyfive como tema de reserva
# (cuantos menos plugins y temas, menos cosas que puedan tener vulnerabilidades)
$WP plugin delete hello akismet || true
$WP theme delete twentytwentythree twentytwentyfour || true

# actualizamos el nucleo, los plugins y los temas por si hay versiones nuevas con parches de seguridad
# si algo no se puede actualizar no paramos el despliegue, solo avisamos-->
# wp-cli da error cuando no actualiza nada, por ejemplo cuando el tema que trae wordpress
# tiene una version mas nueva que la que conoce el repositorio de wordpress.org ("version higher than expected")
$WP core update || echo "AVISO--> no se ha podido actualizar el nucleo de wordpress"
$WP plugin update --all || echo "AVISO--> no se ha actualizado ningun plugin"
$WP theme update --all || echo "AVISO--> no se ha actualizado ningun tema"

# limitamos los intentos de inicio de sesion con el plugin limit login attempts reloaded-->
# allowed_retries (intentos permitidos) y lockout_duration (segundos que se bloquea la ip)
$WP plugin install limit-login-attempts-reloaded --activate
$WP option update limit_login_allowed_retries $LOGIN_I
$WP option update limit_login_lockout_duration $LOGIN_T

# por defecto la pagina de autor del administrador es /author/feliadmin/, enseñando su usuario de inicio de sesion,
# asi que cambiamos esa parte de la url (el slug) por "feli" para que nadie vea con que usuario se entra
$WP user update "$ADMIN_U" --user_nicename=feli --display_name="Feli"

# creamos un plugin "mu" (must use, se carga siempre y no se puede desactivar desde el panel) que-->
# oculta la version de wordpress (meta generator, feeds y el ?ver= de css y js),
# quita los emojis (su script tambien lleva la version),
# y evita que se puedan sacar los usuarios por la api rest, por ?author=N y por el sitemap de usuarios
mkdir -p $DIR_WP/wp-content/mu-plugins
cat > $DIR_WP/wp-content/mu-plugins/feli-seguridad.php <<'EOF'
<?php
/*
 * Plugin Name: Feli seguridad
 * Description: oculta la version de wordpress y evita la enumeracion de usuarios
 */

// quitamos la etiqueta meta generator del head y el generator de los feeds
remove_action('wp_head', 'wp_generator');
add_filter('the_generator', '__return_empty_string');

// quitamos el ?ver= de los css y js cuando es la version de wordpress
function feli_quitar_version($src) {
    if ($src && strpos($src, 'ver=' . get_bloginfo('version')) !== false) {
        $src = remove_query_arg('ver', $src);
    }
    return $src;
}
add_filter('style_loader_src', 'feli_quitar_version', 9999);
add_filter('script_loader_src', 'feli_quitar_version', 9999);

// quitamos los emojis, ya que su script tambien muestra la version
remove_action('wp_head', 'print_emoji_detection_script', 7);
remove_action('wp_print_styles', 'print_emoji_styles');

// la lista de usuarios de la api rest solo la ve quien ha iniciado sesion
add_filter('rest_endpoints', function ($rutas) {
    if (!is_user_logged_in()) {
        unset($rutas['/wp/v2/users'], $rutas['/wp/v2/users/(?P<id>[\d]+)']);
    }
    return $rutas;
});

// ?author=N fuera del panel redirige a la portada en vez de a la pagina del usuario
add_action('init', function () {
    if (!is_admin() && isset($_GET['author'])) {
        wp_safe_redirect(home_url('/'), 301);
        exit;
    }
});

// quitamos los usuarios del sitemap
add_filter('wp_sitemaps_add_provider', function ($proveedor, $nombre) {
    return $nombre === 'users' ? false : $proveedor;
}, 10, 2);
EOF

# volvemos a dejar el propietario y los permisos correctos, ya que hemos creado y actualizado ficheros
chown -R www-data:www-data $DIR_WP
find $DIR_WP -type d -exec chmod 755 {} \;
find $DIR_WP -type f -exec chmod 644 {} \;
chmod 640 $DIR_WP/wp-config.php
```

---

# Comprobaciones

---

## Máquina y pila LEMP

---

Empezamos comprobando el estado de la maquina—>

![imagen.png](img/imagen%207.png)

A continuación accedemos a la maquina con `vagrant ssh` y comprobamos el hostname—>

![imagen.png](img/imagen%208.png)

Pasamos a comprobar el estado de los servicios—>

![imagen.png](img/imagen%209.png)

![imagen.png](img/imagen%2010.png)

![imagen.png](img/imagen%2011.png)

Pasamos a revisar los puertos en escucha—>

![imagen.png](img/imagen%2012.png)

Seguimos con la comprobacion de los limites de subida en PHP y Nginx—>

![imagen.png](img/imagen%2013.png)

Seguimos con comprobaciones en la BD, lo primero vamos a ver las BBDD—>

![imagen.png](img/imagen%2014.png)

Seguimos con los usuarios—>

![imagen.png](img/imagen%2015.png)

Y los permisos del usuario de Wordpress—>

![imagen.png](img/imagen%2016.png)

Para acabar con las reglas de Firewall—>

![imagen.png](img/imagen%2017.png)

---

## Wordpress

---

Para esta parte nos desplazamos a la carpeta de Worpress con `cd /var/www/wordpress`. Una vez dentro lo primero que vamos a estar comprobando va a ser los usuarios y roles—>

![imagen.png](img/imagen%2018.png)

Comprobamos también los plugins—>

![imagen.png](img/imagen%2019.png)

y los temas—>

![imagen.png](img/imagen%2020.png)

Seguimos revisando varios ajustes del sitio, como titulo, zona horaria, enlaces permanentes y por ultimo idioma—>

![imagen.png](img/imagen%2021.png)

Comprobamos los permisos tanto de carpetas como de ficheros—>

![imagen.png](img/imagen%2022.png)

> Negamos que pueda ser wp-config.php, ya que este exclusivamente sabemos que tiene 640 de permisos.
> 

---

## HTTPS

---

Empezamos comprobando los datos del certificado—>

![imagen.png](img/imagen%2023.png)

Seguimos con los ajustes de HTTPS y seguridad en el wp-config.php—>

![imagen.png](img/imagen%2024.png)

A continuación comprobamos la redirección y HTTP/2—>

![imagen.png](img/imagen%2025.png)

Accedemos a la pagina desde el navegador del anfitrión—>

![imagen.png](img/imagen%2026.png)

> Podemos acceder al certificado—>
> 
> 
> ![imagen.png](img/imagen%2027.png)
> 

Y por ultimo continuamos para poder ver nuestro blog—>

![imagen.png](img/imagen%2028.png)

---

## Seguridad

---

Empezamos comprobando las versiones ocultas y cabeceras con un curl—>

![imagen.png](img/imagen%2029.png)

Probamos a acede a los ficheros que bloqueamos—>

![imagen.png](img/imagen%2030.png)

![imagen.png](img/imagen%2031.png)

Ahora accedemos como admin, para comprobar que ta no esta el editor de archivos de temas en el menú de apariencia, ni el editor de archivos de plugins en plugins—>

![imagen.png](img/imagen%2032.png)

Comprobamos el limite de intentos en la parte de ajustes de “Limit Login Attempts”—>

![imagen.png](img/imagen%2033.png)

Ahora vemos que los usuarios están ocultos—>

![imagen.png](img/imagen%2034.png)

Y por ultimo probamos a subir una imagen de mas de 2MB—>

![imagen.png](img/imagen%2035.png)

---

## Auditoría con WPScan

---

Para la auditoría hemos pasado WPScan dos veces de forma automática durante el `vagrant up`, con nuestro script de aprovisionamiento de WPScan, la primera con WordPress ya instalado y funcionando por HTTPS, pero antes del refuerzo de seguridad, y la segunda justo después del aprovisionamiento de seguridad, los dos escaneos se han hecho desde dentro de la máquina contra `https://localhost:8443`, buscando usuarios, plugins y temas populares, copias de seguridad del `wp-config.php` y exportaciones de la BD, y con el token gratuito de la API de WPScan, para que también nos mostrara las vulnerabilidades conocidas. Sus resultados se guardan en la carpeta `wpscan` del repositorio (`wpscan-antes.txt` y `wpscan-despues.txt`), y comparándolos sacamos el informe de auditoría.

### Escaneo antes del refuerzo

En el primer escaneo WPScan nos muestra la versión de Nginx en las cabeceras, XML-RPC activado, el `readme.html` accesible, WP-Cron externo, la versión de WordPress (7.2) en el feed RSS, el plugin Akismet y los temas que no usamos, y los cinco usuarios, incluido el administrador `feliadmin`, a través de la API REST, el sitemap y `?author=N`—>

```
_______________________________________________________________
         __          _______   _____
         \ \        / /  __ \ / ____|
          \ \  /\  / /| |__) | (___   ___  __ _ _ __ ®
           \ \/  \/ / |  ___/ \___ \ / __|/ _` | '_ \
            \  /\  /  | |     ____) | (__| (_| | | | |
             \/  \/   |_|    |_____/ \___|\__,_|_| |_|

         WordPress Security Scanner by the WPScan Team
                         Version 3.8.28
       Sponsored by Automattic - https://automattic.com/
       @_WPScan_, @ethicalhack3r, @erwan_lr, @firefart
_______________________________________________________________

[+] URL: https://localhost:8443/ [::1]
[+] Started: Fri Dec 11 11:26:02 2026

Interesting Finding(s):

[+] Headers
 | Interesting Entry: server: nginx/1.22.1
 | Found By: Headers (Passive Detection)
 | Confidence: 100%

[+] robots.txt found: https://localhost:8443/robots.txt
 | Interesting Entries:
 |  - /wp-admin/
 |  - /wp-admin/admin-ajax.php
 | Found By: Robots Txt (Aggressive Detection)
 | Confidence: 100%

[+] XML-RPC seems to be enabled: https://localhost:8443/xmlrpc.php
 | Found By: Direct Access (Aggressive Detection)
 | Confidence: 100%
 | References:
 |  - http://codex.wordpress.org/XML-RPC_Pingback_API
 |  - https://www.rapid7.com/db/modules/auxiliary/scanner/http/wordpress_ghost_scanner/
 |  - https://www.rapid7.com/db/modules/auxiliary/dos/http/wordpress_xmlrpc_dos/
 |  - https://www.rapid7.com/db/modules/auxiliary/scanner/http/wordpress_xmlrpc_login/
 |  - https://www.rapid7.com/db/modules/auxiliary/scanner/http/wordpress_pingback_access/

[+] WordPress readme found: https://localhost:8443/readme.html
 | Found By: Direct Access (Aggressive Detection)
 | Confidence: 100%

[+] The external WP-Cron seems to be enabled: https://localhost:8443/wp-cron.php
 | Found By: Direct Access (Aggressive Detection)
 | Confidence: 60%
 | References:
 |  - https://www.iplocation.net/defend-wordpress-from-ddos
 |  - https://github.com/wpscanteam/wpscan/issues/1299

[+] WordPress version 7.2 identified (Latest, released on 2026-12-08).
 | Found By: Rss Generator (Passive Detection)
 |  - https://localhost:8443/feed/, <generator>https://wordpress.org/?v=7.2</generator>
 |  - https://localhost:8443/comments/feed/, <generator>https://wordpress.org/?v=7.2</generator>

[+] WordPress theme in use: astra
 | Location: https://localhost:8443/wp-content/themes/astra/
 | Latest Version: 4.14.3 (up to date)
 | Last Updated: 2026-11-12T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/astra/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/astra/style.css
 | Style Name: Astra
 | Style URI: https://wpastra.com/
 | Description: The Astra WordPress theme is lightning-fast and highly customizable. It has over 1 million downloads...
 | Author: Brainstorm Force
 | Author URI: https://wpastra.com/about/?utm_source=theme_preview&utm_medium=author_link&utm_campaign=astra_theme
 |
 | Found By: Urls In Homepage (Passive Detection)
 | Confirmed By: Urls In 404 Page (Passive Detection)
 |
 | Version: 4.14.4 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/astra/style.css, Match: 'Version: 4.14.4'

[+] Enumerating Most Popular Plugins (via Passive and Aggressive Methods)

 Checking Known Locations -: |=================================================|
[+] Checking Plugin Versions (via Passive and Aggressive Methods)

[i] Plugin(s) Identified:

[+] *
 | Location: https://localhost:8443/wp-content/plugins/*/
 |
 | Found By: Urls In Homepage (Passive Detection)
 | Confirmed By: Urls In 404 Page (Passive Detection)
 |
 | The version could not be determined.

[+] akismet
 | Location: https://localhost:8443/wp-content/plugins/akismet/
 | Latest Version: 5.7.2 (up to date)
 | Last Updated: 2026-08-18T23:42:00.000Z
 | Readme: https://localhost:8443/wp-content/plugins/akismet/readme.txt
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/akismet/, status: 200
 |
 | Version: 5.7.2 (100% confidence)
 | Found By: Readme - Stable Tag (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/akismet/readme.txt
 | Confirmed By: Readme - ChangeLog Section (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/akismet/readme.txt

[+] classic-editor
 | Location: https://localhost:8443/wp-content/plugins/classic-editor/
 | Latest Version: 1.7.0 (up to date)
 | Last Updated: 2026-05-28T01:51:00.000Z
 | Readme: https://localhost:8443/wp-content/plugins/classic-editor/readme.txt
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-editor/, status: 403
 |
 | Version: 1.7.0 (80% confidence)
 | Found By: Readme - Stable Tag (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-editor/readme.txt

[+] classic-widgets
 | Location: https://localhost:8443/wp-content/plugins/classic-widgets/
 | Latest Version: 0.3 (up to date)
 | Last Updated: 2025-12-08T10:52:00.000Z
 | Readme: https://localhost:8443/wp-content/plugins/classic-widgets/readme.txt
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-widgets/, status: 403
 |
 | Version: 0.3 (80% confidence)
 | Found By: Readme - Stable Tag (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-widgets/readme.txt

[+] Enumerating Most Popular Themes (via Passive and Aggressive Methods)

 Checking Known Locations -: |=================================================|
[+] Checking Theme Versions (via Passive and Aggressive Methods)

[i] Theme(s) Identified:

[+] astra
 | Location: https://localhost:8443/wp-content/themes/astra/
 | Latest Version: 4.14.3 (up to date)
 | Last Updated: 2026-11-12T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/astra/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/astra/style.css
 | Style Name: Astra
 | Style URI: https://wpastra.com/
 | Description: The Astra WordPress theme is lightning-fast and highly customizable. It has over 1 million downloads...
 | Author: Brainstorm Force
 | Author URI: https://wpastra.com/about/?utm_source=theme_preview&utm_medium=author_link&utm_campaign=astra_theme
 |
 | Found By: Urls In Homepage (Passive Detection)
 | Confirmed By:
 |  Urls In 404 Page (Passive Detection)
 |  Known Locations (Aggressive Detection)
 |   - https://localhost:8443/wp-content/themes/astra/, status: 200
 |
 | Version: 4.14.4 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/astra/style.css, Match: 'Version: 4.14.4'

[+] twentytwentyfive
 | Location: https://localhost:8443/wp-content/themes/twentytwentyfive/
 | Latest Version: 1.5 (up to date)
 | Last Updated: 2026-05-20T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/twentytwentyfive/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/twentytwentyfive/style.css
 | Style Name: Twenty Twenty-Five
 | Style URI: https://wordpress.org/themes/twentytwentyfive/
 | Description: Twenty Twenty-Five emphasizes simplicity and adaptability. It offers flexible design options, suppor...
 | Author: the WordPress team
 | Author URI: https://wordpress.org
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentyfive/, status: 403
 |
 | Version: 1.6 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentyfive/style.css, Match: 'Version: 1.6'

[+] twentytwentyfour
 | Location: https://localhost:8443/wp-content/themes/twentytwentyfour/
 | Latest Version: 1.5 (up to date)
 | Last Updated: 2026-05-20T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/twentytwentyfour/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/twentytwentyfour/style.css
 | Style Name: Twenty Twenty-Four
 | Style URI: https://wordpress.org/themes/twentytwentyfour/
 | Description: Twenty Twenty-Four is designed to be flexible, versatile and applicable to any website. Its collecti...
 | Author: the WordPress team
 | Author URI: https://wordpress.org
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentyfour/, status: 403
 |
 | Version: 1.7 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentyfour/style.css, Match: 'Version: 1.7'

[+] twentytwentythree
 | Location: https://localhost:8443/wp-content/themes/twentytwentythree/
 | Latest Version: 1.6 (up to date)
 | Last Updated: 2024-11-13T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/twentytwentythree/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/twentytwentythree/style.css
 | Style Name: Twenty Twenty-Three
 | Style URI: https://wordpress.org/themes/twentytwentythree
 | Description: Twenty Twenty-Three is designed to take advantage of the new design tools introduced in WordPress 6....
 | Author: the WordPress team
 | Author URI: https://wordpress.org
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentythree/, status: 403
 |
 | Version: 1.8 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentythree/style.css, Match: 'Version: 1.8'

[+] Enumerating Config Backups (via Passive and Aggressive Methods)

 Checking Config Backups -: |==================================================|

[i] No Config Backups Found.

[+] Enumerating DB Exports (via Passive and Aggressive Methods)

 Checking DB Exports -: |======================================================|

[i] No DB Exports Found.

[+] Enumerating Users (via Passive and Aggressive Methods)

 Brute Forcing Author IDs -: |=================================================|

[i] User(s) Identified:

[+] feli_autor
 | Found By: Author Posts - Author Pattern (Passive Detection)
 | Confirmed By:
 |  Wp Json Api (Aggressive Detection)
 |   - https://localhost:8443/wp-json/wp/v2/users/?per_page=100&page=1
 |  Author Sitemap (Aggressive Detection)
 |   - https://localhost:8443/wp-sitemap-users-1.xml
 |  Author Id Brute Forcing - Author Pattern (Aggressive Detection)

[+] Autor de Feli
 | Found By: Rss Generator (Passive Detection)
 | Confirmed By: Rss Generator (Aggressive Detection)

[+] feliadmin
 | Found By: Author Id Brute Forcing - Author Pattern (Aggressive Detection)

[+] feli_editor
 | Found By: Author Id Brute Forcing - Author Pattern (Aggressive Detection)

[+] feli_colaborador
 | Found By: Author Id Brute Forcing - Author Pattern (Aggressive Detection)

[+] WPScan DB API OK
 | Plan: free
 | Requests Done (during the scan): 9
 | Requests Remaining: 16

[+] Finished: Fri Dec 11 11:27:28 2026
[+] Requests Done: 2212
[+] Cached Requests: 34
[+] Data Sent: 602.938 KB
[+] Data Received: 1.862 MB
[+] Memory used: 327.062 MB
[+] Elapsed time: 00:01:26
```

### Escaneo después del refuerzo

En el segundo escaneo ya no aparecen ni la versión de Nginx, ni XML-RPC, ni el `readme.html`, ni la versión de WordPress (“The WordPress version could not be detected”), ni Akismet ni los temas que no usamos, y de los usuarios solo se ve `feli_autor` y su nombre a mostrar, a cambio aparecen nuestro plugin “mu”, la cabecera de seguridad `referrer-policy` y el plugin Limit Login Attempts Reloaded—>

```
_______________________________________________________________
         __          _______   _____
         \ \        / /  __ \ / ____|
          \ \  /\  / /| |__) | (___   ___  __ _ _ __ ®
           \ \/  \/ / |  ___/ \___ \ / __|/ _` | '_ \
            \  /\  /  | |     ____) | (__| (_| | | | |
             \/  \/   |_|    |_____/ \___|\__,_|_| |_|

         WordPress Security Scanner by the WPScan Team
                         Version 3.8.28
       Sponsored by Automattic - https://automattic.com/
       @_WPScan_, @ethicalhack3r, @erwan_lr, @firefart
_______________________________________________________________

[+] URL: https://localhost:8443/ [::1]
[+] Started: Fri Dec 11 11:43:17 2026

Interesting Finding(s):

[+] Headers
 | Interesting Entries:
 |  - server: nginx
 |  - referrer-policy: strict-origin-when-cross-origin
 | Found By: Headers (Passive Detection)
 | Confidence: 100%

[+] robots.txt found: https://localhost:8443/robots.txt
 | Interesting Entries:
 |  - /wp-admin/
 |  - /wp-admin/admin-ajax.php
 | Found By: Robots Txt (Aggressive Detection)
 | Confidence: 100%

[+] This site has 'Must Use Plugins': https://localhost:8443/wp-content/mu-plugins/
 | Found By: Direct Access (Aggressive Detection)
 | Confidence: 80%
 | Reference: http://codex.wordpress.org/Must_Use_Plugins

[+] The external WP-Cron seems to be enabled: https://localhost:8443/wp-cron.php
 | Found By: Direct Access (Aggressive Detection)
 | Confidence: 60%
 | References:
 |  - https://www.iplocation.net/defend-wordpress-from-ddos
 |  - https://github.com/wpscanteam/wpscan/issues/1299

Fingerprinting the version -: |================================================|
[i] The WordPress version could not be detected.

[+] WordPress theme in use: astra
 | Location: https://localhost:8443/wp-content/themes/astra/
 | Latest Version: 4.14.3 (up to date)
 | Last Updated: 2026-11-12T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/astra/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/astra/style.css
 | Style Name: Astra
 | Style URI: https://wpastra.com/
 | Description: The Astra WordPress theme is lightning-fast and highly customizable. It has over 1 million downloads...
 | Author: Brainstorm Force
 | Author URI: https://wpastra.com/about/?utm_source=theme_preview&utm_medium=author_link&utm_campaign=astra_theme
 |
 | Found By: Urls In Homepage (Passive Detection)
 | Confirmed By: Urls In 404 Page (Passive Detection)
 |
 | Version: 4.14.4 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/astra/style.css, Match: 'Version: 4.14.4'

[+] Enumerating Most Popular Plugins (via Passive and Aggressive Methods)

 Checking Known Locations -: |=================================================|
[+] Checking Plugin Versions (via Passive and Aggressive Methods)

[i] Plugin(s) Identified:

[+] *
 | Location: https://localhost:8443/wp-content/plugins/*/
 |
 | Found By: Urls In Homepage (Passive Detection)
 | Confirmed By: Urls In 404 Page (Passive Detection)
 |
 | The version could not be determined.

[+] classic-editor
 | Location: https://localhost:8443/wp-content/plugins/classic-editor/
 | Latest Version: 1.7.0 (up to date)
 | Last Updated: 2026-05-28T01:51:00.000Z
 | Readme: https://localhost:8443/wp-content/plugins/classic-editor/readme.txt
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-editor/, status: 403
 |
 | Version: 1.7.0 (80% confidence)
 | Found By: Readme - Stable Tag (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-editor/readme.txt

[+] classic-widgets
 | Location: https://localhost:8443/wp-content/plugins/classic-widgets/
 | Latest Version: 0.3 (up to date)
 | Last Updated: 2025-12-08T10:52:00.000Z
 | Readme: https://localhost:8443/wp-content/plugins/classic-widgets/readme.txt
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-widgets/, status: 403
 |
 | Version: 0.3 (80% confidence)
 | Found By: Readme - Stable Tag (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/classic-widgets/readme.txt

[+] limit-login-attempts-reloaded
 | Location: https://localhost:8443/wp-content/plugins/limit-login-attempts-reloaded/
 | Latest Version: 3.4.12 (up to date)
 | Last Updated: 2026-12-08T08:53:00.000Z
 | Readme: https://localhost:8443/wp-content/plugins/limit-login-attempts-reloaded/readme.txt
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/limit-login-attempts-reloaded/, status: 403
 |
 | Version: 3.4.13 (100% confidence)
 | Found By: Readme - Stable Tag (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/limit-login-attempts-reloaded/readme.txt
 | Confirmed By: Readme - ChangeLog Section (Aggressive Detection)
 |  - https://localhost:8443/wp-content/plugins/limit-login-attempts-reloaded/readme.txt

[+] Enumerating Most Popular Themes (via Passive and Aggressive Methods)

 Checking Known Locations -: |=================================================|
[+] Checking Theme Versions (via Passive and Aggressive Methods)

[i] Theme(s) Identified:

[+] astra
 | Location: https://localhost:8443/wp-content/themes/astra/
 | Latest Version: 4.14.3 (up to date)
 | Last Updated: 2026-11-12T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/astra/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/astra/style.css
 | Style Name: Astra
 | Style URI: https://wpastra.com/
 | Description: The Astra WordPress theme is lightning-fast and highly customizable. It has over 1 million downloads...
 | Author: Brainstorm Force
 | Author URI: https://wpastra.com/about/?utm_source=theme_preview&utm_medium=author_link&utm_campaign=astra_theme
 |
 | Found By: Urls In Homepage (Passive Detection)
 | Confirmed By:
 |  Urls In 404 Page (Passive Detection)
 |  Known Locations (Aggressive Detection)
 |   - https://localhost:8443/wp-content/themes/astra/, status: 200
 |
 | Version: 4.14.4 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/astra/style.css, Match: 'Version: 4.14.4'

[+] twentytwentyfive
 | Location: https://localhost:8443/wp-content/themes/twentytwentyfive/
 | Latest Version: 1.5 (up to date)
 | Last Updated: 2026-05-20T00:00:00.000Z
 | Readme: https://localhost:8443/wp-content/themes/twentytwentyfive/readme.txt
 | Style URL: https://localhost:8443/wp-content/themes/twentytwentyfive/style.css
 | Style Name: Twenty Twenty-Five
 | Style URI: https://wordpress.org/themes/twentytwentyfive/
 | Description: Twenty Twenty-Five emphasizes simplicity and adaptability. It offers flexible design options, suppor...
 | Author: the WordPress team
 | Author URI: https://wordpress.org
 |
 | Found By: Known Locations (Aggressive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentyfive/, status: 403
 |
 | Version: 1.6 (80% confidence)
 | Found By: Style (Passive Detection)
 |  - https://localhost:8443/wp-content/themes/twentytwentyfive/style.css, Match: 'Version: 1.6'

[+] Enumerating Config Backups (via Passive and Aggressive Methods)

 Checking Config Backups -: |==================================================|

[i] No Config Backups Found.

[+] Enumerating DB Exports (via Passive and Aggressive Methods)

 Checking DB Exports -: |======================================================|

[i] No DB Exports Found.

[+] Enumerating Users (via Passive and Aggressive Methods)

 Brute Forcing Author IDs -: |=================================================|

[i] User(s) Identified:

[+] feli_autor
 | Found By: Author Posts - Author Pattern (Passive Detection)

[+] Autor de Feli
 | Found By: Rss Generator (Passive Detection)
 | Confirmed By: Rss Generator (Aggressive Detection)

[+] WPScan DB API OK
 | Plan: free
 | Requests Done (during the scan): 6
 | Requests Remaining: 9

[+] Finished: Fri Dec 11 11:45:10 2026
[+] Requests Done: 3474
[+] Cached Requests: 32
[+] Data Sent: 1.095 MB
[+] Data Received: 59.516 MB
[+] Memory used: 341.988 MB
[+] Elapsed time: 00:01:52
```

### Informe de auditoría

Comparando los dos escaneos, y añadiendo las medidas que pide el enunciado y que WPScan no comprueba (revisión manual), el informe de auditoría queda así—>

| Hallazgo | Riesgo | Medida aplicada | Resultado después |
| --- | --- | --- | --- |
| Versión de Nginx visible en la cabecera Server (nginx/1.22.1) | Bajo | server_tokens off en el nginx.conf | Corregido: server: nginx, sin versión |
| XML-RPC activado (xmlrpc.php) | Alto | Bloqueado en Nginx con deny all | Corregido: ya no aparece |
| readme.html accesible | Bajo | Fichero borrado y regla de Nginx que devuelve un 404 | Corregido: ya no aparece |
| Versión de WordPress (7.2) visible en el feed RSS | Medio | Plugin “mu” que quita el generator, el ?ver= de CSS y JS y los emojis | Corregido: WPScan no puede detectar la versión |
| Enumeración de los 5 usuarios, incluido el administrador feliadmin, por la API REST, el sitemap y ?author=N | Alto | Plugin “mu” que oculta los usuarios en la API REST y en el sitemap y redirige ?author=N, y cambio del slug del administrador a feli | Parcialmente corregido: el administrador ya no aparece; solo sale feli_autor (por la URL de la página de autor de su entrada) y su nombre a mostrar, que no sirve para iniciar sesión |
| Plugin Akismet instalado y sin usar | Bajo | Borrado con WP-CLI, junto con Hello Dolly | Corregido: ya no aparece |
| Temas Twenty Twenty-Three y Twenty Twenty-Four sin usar | Bajo | Borrados con WP-CLI | Corregido: solo queda Twenty Twenty-Five como tema de reserva |
| WP-Cron externo accesible (wp-cron.php) | Bajo | DISABLE_WP_CRON, cron del sistema con WP-CLI cada 5 minutos y wp-cron.php solo accesible desde 127.0.0.1 | Sigue apareciendo, pero es un falso positivo: WPScan se ejecuta dentro de la máquina, desde 127.0.0.1, la única IP permitida; desde fuera devuelve un 403 |
| Versiones de plugins y temas visibles por su readme.txt y style.css | Bajo | No se aplica, ya que todos están en su última versión y sin vulnerabilidades conocidas | Sigue apareciendo |
| Intentos de inicio de sesión ilimitados (revisión manual) | Alto | Plugin Limit Login Attempts Reloaded, con 3 intentos y 20 minutos de bloqueo | Corregido: el plugin aparece activo en el escaneo |
| Editor de temas y plugins en el panel (revisión manual) | Alto | DISALLOW_FILE_EDIT en el wp-config.php | Corregido: el editor ya no aparece en el panel |

Además de lo que recoge la tabla, debemos tener en cuenta lo siguiente—>

- Los dos escaneos se hicieron con el token de la API y no encontraron ninguna vulnerabilidad conocida, ya que el núcleo, los plugins y el tema están en su última versión.
- En el escaneo de después aparecen dos hallazgos nuevos que son consecuencia de nuestras propias medidas: la carpeta de plugins “mu” (solo indica que existe, no su contenido) y la cabecera de seguridad `referrer-policy` que hemos añadido.
- El `robots.txt` es normal en cualquier WordPress y no supone ningún riesgo, y el plugin `*` es un falso positivo de WPScan, que confunde con un plugin una ruta con comodín (`/wp-content/plugins/*/`) que WordPress pone en la portada.
- No se encontraron copias de seguridad del `wp-config.php` ni exportaciones de la BD, ni antes ni después.

---

# Incidencias

---

**-Paquete de WordPress en español no disponible**

Al lanzar el aprovisionamiento de WordPress, WP-CLI devolvía el error `Error: The requested locale (es_ES) was not found.`, ya que WordPress 7.2 acababa de publicarse y su paquete en español todavía no estaba disponible, y como el script tiene `set -e`, el despliegue se paraba. Lo solucionamos haciendo que, si falla la descarga en español, el script descargue WordPress en inglés e instale después el español como paquete de idioma con `wp language core install`, borrando también el contenido de ejemplo en inglés.

**-Máquina con el mismo nombre en VirtualBox**

Al volver a lanzar el `vagrant up` después de destruir la máquina, Vagrant no podía ponerle el nombre `lempfeli`, ya que VirtualBox devolvía el error `Could not rename the directory ... to 'C:\Users\kime\VirtualBox VMs\lempfeli' (VERR_ALREADY_EXISTS)`, porque de la máquina anterior habían quedado restos en VirtualBox. Lo solucionamos borrando la máquina a medio crear con `vagrant destroy -f`, eliminando los restos de la anterior (su registro en VirtualBox y su carpeta en `VirtualBox VMs`) y volviendo a lanzar el `vagrant up`.

**-Error al actualizar los temas**

En el aprovisionamiento de seguridad, `wp theme update --all` devolvía `Warning: twentytwentyfive: version higher than expected.` y `Error: No themes updated.`, ya que WordPress 7.2 trae el tema Twenty Twenty-Five en una versión más nueva que la que todavía anunciaba el repositorio de [wordpress.org](http://wordpress.org), y WP-CLI lo trata como un error, por lo que el `set -e` paraba el despliegue. Lo solucionamos haciendo que las actualizaciones del núcleo, los plugins y los temas solo avisen si no se puede actualizar algo (`|| echo "AVISO--> ..."`), y relanzamos los aprovisionamientos que faltaban con `vagrant provision --provision-with seguridad,wpscan-despues`.

**-Resultados del segundo WPScan iguales a los del primero**

El escaneo de después seguía mostrando la versión de Nginx, el `readme.html`, la versión de WordPress y los usuarios, aunque comprobando a mano con `curl` el refuerzo sí estaba aplicado. La causa era la caché de WPScan, que guarda las respuestas durante 10 minutos, y como los dos escaneos se lanzan casi seguidos, muchas respuestas del segundo salían de la caché del primero (`Cached Requests: 97` frente a `34`). Lo solucionamos añadiendo la opción `--clear-cache` al comando de WPScan y volviendo a lanzar el escaneo con `vagrant provision --provision-with wpscan-despues`.

---

# Bibliografía

---

- Documentación de los comandos de WP-CLI: [https://developer.wordpress.org/cli/commands/](https://developer.wordpress.org/cli/commands/)
- Refuerzo de la seguridad de WordPress (Hardening WordPress): [https://developer.wordpress.org/advanced-administration/security/hardening/](https://developer.wordpress.org/advanced-administration/security/hardening/)
- Documentación de Nginx: [https://nginx.org/en/docs/](https://nginx.org/en/docs/)
- WPScan: [https://github.com/wpscanteam/wpscan](https://github.com/wpscanteam/wpscan)
- Documentación de Vagrant: [https://developer.hashicorp.com/vagrant/docs](https://developer.hashicorp.com/vagrant/docs)
- Comando `openssl req`: [https://docs.openssl.org/3.0/man1/openssl-req/](https://docs.openssl.org/3.0/man1/openssl-req/)
- Plugin Limit Login Attempts Reloaded: [https://wordpress.org/plugins/limit-login-attempts-reloaded/](https://wordpress.org/plugins/limit-login-attempts-reloaded/)
- Plugin Classic Widgets: [https://wordpress.org/plugins/classic-widgets/](https://wordpress.org/plugins/classic-widgets/)
- Repositorios de referencia de compañeros: [https://github.com/cblancos08/Pila-Lemp](https://github.com/cblancos08/Pila-Lemp) y [https://github.com/asanchezl9/Pila-LEMP](https://github.com/asanchezl9/Pila-LEMP)
- Uso de herramientas de IA: Claude, para resolver los problemas que nos fueron saliendo durante el despliegue (los que recogemos en las incidencias) y para la parte de seguridad y de auditoría con WPScan.

---

# Screencast

---

[Ver screencast](screencash.mp4)