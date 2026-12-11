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
