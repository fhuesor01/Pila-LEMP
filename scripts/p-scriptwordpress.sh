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
